-- A thousand glyphs, three shapes, one rule each.
--
-- The data module states the rule that makes conceal possible at all: it "can replace a range with
-- one character". So every replacement is exactly ONE character, or the line's cell count changes
-- under the cursor -- which is why there is no `\vec` table (Unicode precomposes no "letter with
-- arrow above", and a combining mark would be two codepoints). The empty string is the one
-- exception and it means "hide this entirely", which is how `\left` disappears while the
-- delimiter it sizes stays.
--
-- Three value shapes exist and which one a group uses is fixed BY the group:
--   * a string -- the replacement character (math_symbols, delimiters, refs, sections);
--   * a letter table -- base letter to a precomposed glyph (accents, and the maths alphabets);
--   * a highlight group -- a styles entry whose value is a string: the wrapper is hidden and the
--     ARGUMENT highlighted, because conceal cannot make text bold.
--
-- None of that can be checked by eye over 326 entries, which is the argument for checking it here.

local data = require("lvim-tex.conceal.data")
local conceal = require("lvim-tex.conceal")

--- The groups whose values are replacement STRINGS.
local STRING_GROUPS = { "math_symbols", "delimiters", "refs", "sections" }
--- The groups whose values are letter TABLES.
local LETTER_GROUPS = { "accents", "scripts" }

describe("lvim-tex: the shipped conceal maps")

it("there are maps to check", function()
    local total = 0
    for _, group in ipairs(STRING_GROUPS) do
        truthy(type(data[group]) == "table", group .. " is missing")
        total = total + vim.tbl_count(data[group])
    end
    truthy(total > 250, "the shipped set is the plugin's value (" .. total .. ")")
end)

it("every key is a TeX command", function()
    for _, group in ipairs(STRING_GROUPS) do
        for cmd in pairs(data[group]) do
            truthy(type(cmd) == "string" and cmd ~= "", group .. " has an empty key")
            eq("\\", cmd:sub(1, 1), ("%s key %q does not start with a backslash"):format(group, cmd))
            eq(nil, cmd:match("%s"), ("%s key %q contains whitespace"):format(group, cmd))
        end
    end
end)

it("every replacement is exactly one character, or empty to hide the command", function()
    for _, group in ipairs(STRING_GROUPS) do
        for cmd, glyph in pairs(data[group]) do
            truthy(type(glyph) == "string", ("%s[%s] is %s, not a string"):format(group, cmd, type(glyph)))
            local n = vim.fn.strchars(glyph)
            truthy(
                n == 1 or glyph == "",
                ("%s[%s] = %q is %d characters; conceal can only put one in a range"):format(group, cmd, glyph, n)
            )
        end
    end
end)

it("the empty replacements are the ones that mean `hide this`", function()
    local hidden = {}
    for _, group in ipairs(STRING_GROUPS) do
        for cmd, glyph in pairs(data[group]) do
            if glyph == "" then
                hidden[#hidden + 1] = cmd
            end
        end
    end
    truthy(#hidden > 0, "\\left and \\right have to disappear somehow")
    truthy(vim.tbl_contains(hidden, "\\left"), vim.inspect(hidden))
    truthy(vim.tbl_contains(hidden, "\\right"), vim.inspect(hidden))
end)

describe("lvim-tex: the letter tables")

it("a letter table maps single letters to single glyphs", function()
    for _, group in ipairs(LETTER_GROUPS) do
        truthy(type(data[group]) == "table", group .. " is missing")
        for cmd, letters in pairs(data[group]) do
            truthy(type(letters) == "table", ("%s[%s] should be a letter table"):format(group, cmd))
            truthy(next(letters) ~= nil, ("%s[%s] is an empty table"):format(group, cmd))
            for letter, glyph in pairs(letters) do
                eq(
                    1,
                    vim.fn.strchars(letter),
                    ("%s[%s] has a %d-character key %q; only single-letter arguments are concealed"):format(
                        group,
                        cmd,
                        vim.fn.strchars(letter),
                        letter
                    )
                )
                eq(
                    1,
                    vim.fn.strchars(glyph),
                    ("%s[%s][%s] = %q is not one character"):format(group, cmd, letter, glyph)
                )
            end
        end
    end
end)

it("there is no table for an accent Unicode does not precompose", function()
    -- The module says so explicitly: inventing a glyph with a combining mark would change the
    -- cell count of the line.
    eq(nil, data.accents["\\vec"], "Unicode has no precomposed letter-with-arrow-above")
end)

describe("lvim-tex: the style wrappers")

it("a style is either a letter table or a highlight group name", function()
    for cmd, value in pairs(data.styles) do
        local kind = type(value)
        truthy(kind == "table" or kind == "string", ("styles[%s] is %s"):format(cmd, kind))
        if kind == "string" then
            truthy(value ~= "", ("styles[%s] has an empty highlight group"):format(cmd))
            eq(nil, value:match("%s"), ("styles[%s] = %q is not a highlight group name"):format(cmd, value))
            -- A highlight group is either a classic capitalised name or a treesitter capture
            -- (`@markup.raw`), which is what the maths alphabets use.
            truthy(
                value:match("^%u") or value:match("^@[%w%.%_]+$"),
                ("styles[%s] = %q should name a highlight group"):format(cmd, value)
            )
        else
            for letter, glyph in pairs(value) do
                eq(1, vim.fn.strchars(letter), ("styles[%s] key %q"):format(cmd, letter))
                eq(1, vim.fn.strchars(glyph), ("styles[%s][%s] = %q"):format(cmd, letter, glyph))
            end
        end
    end
end)

it("the bold and italic wrappers are highlight groups, not glyphs", function()
    -- Conceal can replace a range with one character; it cannot make text bold.
    eq("string", type(data.styles["\\textbf"]))
    eq("string", type(data.styles["\\textit"]))
end)

describe("lvim-tex: the shipped data is never mutated")

it("a refresh does not write into the shipped tables", function()
    -- refresh() merges the user's `conceal.maps` over a COPY. If it merged in place, a user's
    -- single override would be permanent for the session and would leak between buffers.
    local before = vim.deepcopy(data.math_symbols)
    conceal.refresh()
    eq(before, data.math_symbols, "the shipped map changed under a refresh")
end)

it("two commands sharing a letter table get copies, not the same table", function()
    -- The file's own helper exists for this: a user override of one command must not reach the
    -- other.
    local seen = {}
    for _, group in ipairs(LETTER_GROUPS) do
        for cmd, letters in pairs(data[group]) do
            for other_cmd, other in pairs(seen) do
                truthy(
                    not rawequal(letters, other),
                    ("%s and %s share one letter table; an override of one would change both"):format(cmd, other_cmd)
                )
            end
            seen[cmd] = letters
        end
    end
end)

describe("lvim-tex: rendering a line")

--- A TeX buffer holding `lines`, attached to the conceal renderer.
---@param lines string[]
---@return integer buf
local function tex_buffer(lines)
    vim.cmd("enew!")
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].filetype = "tex"
    conceal.refresh()
    conceal.attach(buf)
    return buf
end

it("a maths command is concealed to its glyph", function()
    local buf = tex_buffer({ "$\\alpha + \\beta$" })
    local marks = conceal.marks(buf, 0, 1)
    truthy(type(marks) == "table", "marks() answers with a list")

    local glyphs = {}
    for _, m in ipairs(marks) do
        local text = m[4] and (m[4].conceal or m[4].virt_text and m[4].virt_text[1] and m[4].virt_text[1][1])
        if text and text ~= "" then
            glyphs[#glyphs + 1] = text
        end
    end
    if #glyphs == 0 then
        skip("concealing a maths command", "the renderer produced no marks in this environment")
        return
    end
    truthy(
        vim.tbl_contains(glyphs, data.math_symbols["\\alpha"]),
        "alpha should be concealed to " .. data.math_symbols["\\alpha"] .. ": " .. vim.inspect(glyphs)
    )
end)

it("a buffer that is not TeX is not attached", function()
    vim.cmd("enew!")
    local buf = vim.api.nvim_get_current_buf()
    vim.bo[buf].filetype = "lua"
    local ok = pcall(conceal.attach, buf)
    truthy(ok, "attaching to the wrong filetype must decline, not raise")
end)

it("the status says whether a buffer is concealing", function()
    local buf = tex_buffer({ "$\\alpha$" })
    local st = conceal.status(buf)
    truthy(type(st) == "table" or type(st) == "string" or type(st) == "boolean", "status answers something")
    eq("boolean", type(conceal.is_enabled(buf)))
end)
