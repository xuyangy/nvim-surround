local buffer = require("nvim-surround.buffer")
local config = require("nvim-surround.config")
local functional = require("nvim-surround.functional")
local input = require("nvim-surround.input")

local M = {}

local marker_ns = vim.api.nvim_create_namespace("nvim-surround-marker")
local marker_keys = "asdfghjklqwertyuiopzxcvbnm"
local is_quote_char = function(char)
    return char == "'" or char == '"' or char == "`"
end

local is_escaped = function(line, pos)
    local backslashes = 0
    local index = pos - 1
    while index >= 1 and line:sub(index, index) == "\\" do
        backslashes = backslashes + 1
        index = index - 1
    end
    return backslashes % 2 == 1
end

local pair_lookup = {
    ["("] = { open = "(", close = ")" },
    [")"] = { open = "(", close = ")" },
    ["["] = { open = "[", close = "]" },
    ["]"] = { open = "[", close = "]" },
    ["{"] = { open = "{", close = "}" },
    ["}"] = { open = "{", close = "}" },
    ["<"] = { open = "<", close = ">" },
    [">"] = { open = "<", close = ">" },
}

local get_char_selections = function(char, action)
    if action == "change" then
        return config.get_change(char).target(char)
    end
    return config.get_delete(char)(char)
end

local get_quote_line_selections = function(char, lnum)
    local line = buffer.get_line(lnum)
    local quote_positions = {}
    for col = 1, #line do
        if line:sub(col, col) == char and not is_escaped(line, col) then
            quote_positions[#quote_positions + 1] = col
        end
    end

    local line_selections = {}
    for i = 1, #quote_positions - 1, 2 do
        local left_col = quote_positions[i]
        local right_col = quote_positions[i + 1]
        line_selections[#line_selections + 1] = {
            left = {
                first_pos = { lnum, left_col },
                last_pos = { lnum, left_col },
            },
            right = {
                first_pos = { lnum, right_col },
                last_pos = { lnum, right_col },
            },
        }
    end
    return line_selections
end

local get_pair_line_selections = function(char, lnum)
    local pair = pair_lookup[char]
    if not pair then
        return {}
    end

    local line = buffer.get_line(lnum)
    local open_positions = {}
    local line_selections = {}
    for col = 1, #line do
        local line_char = line:sub(col, col)
        if line_char == pair.open then
            open_positions[#open_positions + 1] = col
        elseif line_char == pair.close and #open_positions > 0 then
            local open_col = open_positions[#open_positions]
            open_positions[#open_positions] = nil
            line_selections[#line_selections + 1] = {
                left = {
                    first_pos = { lnum, open_col },
                    last_pos = { lnum, open_col },
                },
                right = {
                    first_pos = { lnum, col },
                    last_pos = { lnum, col },
                },
            }
        end
    end
    return line_selections
end

local selection_key = function(selections)
    return table.concat({
        selections.left.first_pos[1],
        ":",
        selections.left.first_pos[2],
        ":",
        selections.left.last_pos[1],
        ":",
        selections.left.last_pos[2],
        ":",
        selections.right.first_pos[1],
        ":",
        selections.right.first_pos[2],
        ":",
        selections.right.last_pos[1],
        ":",
        selections.right.last_pos[2],
    })
end

local get_char_at_pos = function(pos)
    local line = buffer.get_line(pos[1])
    return line:sub(pos[2], pos[2])
end

-- Do nothing.
M.NOOP = function() end

-- Repeats a delimiter pair n times.
---@param delimiters delimiter_pair The delimiters to be repeated.
---@param n integer The number of times to repeat the delimiters.
---@return delimiter_pair @The repeated delimiters.
---@nodiscard
M.repeat_delimiters = function(delimiters, n)
    local acc = { { "" }, { "" } }
    for _ = 1, n do
        acc[1][#acc[1]] = acc[1][#acc[1]] .. delimiters[1][1]
        vim.list_extend(acc[1], delimiters[1], 2)
        acc[2][#acc[2]] = acc[2][#acc[2]] .. delimiters[2][1]
        vim.list_extend(acc[2], delimiters[2], 2)
    end
    return acc
end

-- Normalizes a pair of delimiters to use a string[] for both the left and right delimiters
---@param raw_delimiters (string|string[])[] The delimiters to be repeated.
---@return delimiter_pair @The normalized delimiters.
---@nodiscard
M.normalize_delimiters = function(raw_delimiters)
    local lhs = raw_delimiters[1]
    local rhs = raw_delimiters[2]
    return {
        type(lhs) == "string" and { lhs } or lhs,
        type(rhs) == "string" and { rhs } or rhs,
    }
end

-- Gets the nearest two selections for the left and right surrounding pair.
---@param char string|nil A character representing what kind of surrounding pair is to be selected.
---@param action "delete"|"change" A string representing what action is being performed.
---@return selections|nil @A table containing the start and end positions of the delimiters.
---@nodiscard
M.get_nearest_selections = function(char, action)
    char = config.get_alias(char)
    local chars = functional.to_list(config.get_opts().aliases[char] or char)
    if not chars then
        return nil
    end

    local curpos = buffer.get_curpos()
    local winview = vim.fn.winsaveview()

    -- For `*s` / `*c` / `*q` style targets, collect all single-char matches on the current
    -- line and prompt with markers when there is ambiguity.
    local line_candidates = M.collect_line_candidates(chars, action, curpos)
    buffer.set_curpos(curpos)
    vim.fn.winrestview(winview)

    if #line_candidates > 1 then
        local chosen = M.prompt_selection_candidates(line_candidates)
        return chosen and chosen.selections or nil
    end
    if #line_candidates == 1 then
        return line_candidates[1].selections
    end

    local selections_list = {}
    -- Iterate through all possible selections for each aliased character, and find the closest pair
    for _, c in ipairs(chars) do
        local cur_selections = get_char_selections(c, action)
        -- If found, add the current selections to the list of all possible selections
        if cur_selections then
            selections_list[#selections_list + 1] = cur_selections
        end
        -- Reset the cursor position
        buffer.set_curpos(curpos)
    end
    -- Reset the window view (in case some delimiters were off screen)
    vim.fn.winrestview(winview)

    return M.filter_selections_list(selections_list)
end

-- Collect all unique single-char surround candidates on the current line.
---@param chars string[]
---@param action "delete"|"change"
---@param curpos position
---@return { selections: selections, motion_char: string }[]
---@nodiscard
M.collect_line_candidates = function(chars, action, curpos)
    local candidates = {}
    local seen = {}
    for _, c in ipairs(chars) do
        if #c == 1 then
            if is_quote_char(c) then
                for _, selections in ipairs(get_quote_line_selections(c, curpos[1])) do
                    local key = selection_key(selections)
                    if not seen[key] then
                        seen[key] = true
                        candidates[#candidates + 1] = { selections = selections, motion_char = c }
                    end
                end
            else
                local line = buffer.get_line(curpos[1])
                local max_col = math.max(#line, 1)
                for col = 1, max_col do
                    buffer.set_curpos({ curpos[1], col })
                    local selections = get_char_selections(c, action)
                    if selections then
                        local key = selection_key(selections)
                        if not seen[key] then
                            seen[key] = true
                            candidates[#candidates + 1] = { selections = selections, motion_char = c }
                        end
                    end
                end
            end
        end
    end
    return candidates
end

---@param chars string[]
---@param curpos position
---@return { selections: selections, motion_char: string }[]
---@nodiscard
M.collect_textobject_line_candidates = function(chars, curpos)
    local candidates = {}
    local seen = {}
    for _, c in ipairs(chars) do
        if #c == 1 then
            local selections_list
            if is_quote_char(c) then
                selections_list = get_quote_line_selections(c, curpos[1])
            else
                selections_list = get_pair_line_selections(c, curpos[1])
            end
            for _, selections in ipairs(selections_list) do
                local key = selection_key(selections)
                if not seen[key] then
                    seen[key] = true
                    candidates[#candidates + 1] = { selections = selections, motion_char = c }
                end
            end
        end
    end
    return candidates
end

---@param selections selections
---@return string
---@nodiscard
M.selection_key = function(selections)
    return selection_key(selections)
end

---@param pos1 position
---@param pos2 position
---@return boolean
---@nodiscard
M.position_before = function(pos1, pos2)
    return pos1[1] < pos2[1] or pos1[1] == pos2[1] and pos1[2] < pos2[2]
end

---@param pos1 position
---@param pos2 position
---@return boolean
---@nodiscard
M.position_equal = function(pos1, pos2)
    return pos1[1] == pos2[1] and pos1[2] == pos2[2]
end

-- Draw virtual-line markers for a list of selection candidates.
---@param selections_list selections[]
---@param selection_to_marker table<selections, string>
M.draw_selection_markers = function(selections_list, selection_to_marker)
    local markers_by_line = {}
    local bufnr = vim.api.nvim_get_current_buf()

    for _, selections in ipairs(selections_list) do
        local marker = selection_to_marker[selections]
        local marker_positions = { selections.left.first_pos, selections.right.first_pos }
        for _, pos in ipairs(marker_positions) do
            markers_by_line[pos[1]] = markers_by_line[pos[1]] or {}
            markers_by_line[pos[1]][#markers_by_line[pos[1]] + 1] = {
                col = pos[2],
                marker = marker,
            }
        end
    end

    for lnum, markers in pairs(markers_by_line) do
        table.sort(markers, function(left, right)
            return left.col < right.col
        end)

        local line = buffer.get_line(lnum)
        local last_display_col = 0
        local chunks = {}
        for _, marker in ipairs(markers) do
            local display_col = vim.fn.strdisplaywidth(line:sub(1, marker.col - 1))
            local spaces = string.rep(" ", math.max(0, display_col - last_display_col))
            chunks[#chunks + 1] = { spaces .. marker.marker, "NvimSurroundMarker" }
            last_display_col = display_col + #marker.marker
        end

        if #chunks > 0 then
            vim.api.nvim_buf_set_extmark(bufnr, marker_ns, lnum - 1, 0, {
                virt_lines = { chunks },
            })
        end
    end
end

-- Prompt for a selection when more than one candidate surround is found.
---@param selections_list selections[]
---@return selections|nil
---@nodiscard
M.prompt_selection = function(selections_list)
    local candidates = {}
    for _, selections in ipairs(selections_list) do
        candidates[#candidates + 1] =
            { selections = selections, motion_char = get_char_at_pos(selections.left.first_pos) }
    end
    local chosen = M.prompt_selection_candidates(candidates)
    return chosen and chosen.selections or nil
end

-- Prompt for a candidate selection when more than one surround candidate is found.
---@param candidates { selections: selections, motion_char: string }[]
---@return { selections: selections, motion_char: string }|nil
---@nodiscard
M.prompt_selection_candidates = function(candidates)
    if #candidates == 0 then
        return nil
    end
    if #candidates == 1 then
        return candidates[1]
    end

    table.sort(candidates, function(left, right)
        local left_selections = left.selections
        local right_selections = right.selections
        if not M.position_equal(left_selections.left.first_pos, right_selections.left.first_pos) then
            return M.position_before(left_selections.left.first_pos, right_selections.left.first_pos)
        end
        if not M.position_equal(left_selections.right.first_pos, right_selections.right.first_pos) then
            return M.position_before(left_selections.right.first_pos, right_selections.right.first_pos)
        end
        return M.position_before(left_selections.right.last_pos, right_selections.right.last_pos)
    end)

    if #candidates > #marker_keys then
        vim.notify(
            string.format("Too many surrounds to mark (%d). Showing the first %d.", #candidates, #marker_keys),
            vim.log.levels.WARN
        )
        candidates = { unpack(candidates, 1, #marker_keys) }
    end

    local marker_to_candidate = {}
    local selection_to_marker = {}
    local selections_to_draw = {}
    for i, selections in ipairs(candidates) do
        local marker = marker_keys:sub(i, i)
        marker_to_candidate[marker] = selections
        marker_to_candidate[marker:upper()] = selections
        selection_to_marker[selections.selections] = marker
        selections_to_draw[#selections_to_draw + 1] = selections.selections
    end

    M.draw_selection_markers(selections_to_draw, selection_to_marker)
    vim.cmd.redraw()
    local clear_markers = function()
        vim.api.nvim_buf_clear_namespace(0, marker_ns, 0, -1)
    end
    while true do
        local key = input.get_char()
        if not key then
            clear_markers()
            return nil
        end
        if marker_to_candidate[key] then
            clear_markers()
            return marker_to_candidate[key]
        end
    end
end

---@param char string
---@return boolean
---@nodiscard
M.is_configured_target = function(char)
    local opts = config.get_opts()
    local has_alias = opts.aliases[char] ~= nil
    local has_surround = opts.surrounds[char] ~= nil and char ~= "invalid_key_behavior"
    return has_alias or has_surround
end

---@param char string
---@return selections|false|nil
---@nodiscard
M.get_textobject_candidate = function(char)
    if not M.is_configured_target(char) then
        return nil
    end

    local alias_char = config.get_alias(char)
    local chars = functional.to_list(config.get_opts().aliases[alias_char] or alias_char)
    if not chars then
        return nil
    end

    local curpos = buffer.get_curpos()
    local candidates = M.collect_textobject_line_candidates(chars, curpos)
    if #candidates == 0 then
        return nil
    end
    local chosen = M.prompt_selection_candidates(candidates)
    if not chosen then
        return false
    end
    return chosen.selections
end

-- Filters down a list of selections to the best one, based on the jumping heuristic.
---@param selections_list selections[] The given list of selections.
---@return selections|nil @The best selections from the list.
---@nodiscard
M.filter_selections_list = function(selections_list)
    local curpos = buffer.get_curpos()
    local best_selections
    for _, cur_selections in ipairs(selections_list) do
        if cur_selections then
            best_selections = best_selections or cur_selections
            if buffer.is_inside(curpos, best_selections) then
                -- Handle case where the cursor is inside the nearest selections
                if
                    buffer.is_inside(curpos, cur_selections)
                    and buffer.comes_before(best_selections.left.first_pos, cur_selections.left.first_pos)
                    and buffer.comes_before(cur_selections.right.last_pos, best_selections.right.last_pos)
                then
                    best_selections = cur_selections
                end
            elseif buffer.comes_before(curpos, best_selections.left.first_pos) then
                -- Handle case where the cursor comes before the nearest selections
                if
                    buffer.is_inside(curpos, cur_selections)
                    or buffer.comes_before(curpos, cur_selections.left.first_pos)
                        and buffer.comes_before(cur_selections.left.first_pos, best_selections.left.first_pos)
                then
                    best_selections = cur_selections
                end
            else
                -- Handle case where the cursor comes after the nearest selections
                if
                    buffer.is_inside(curpos, cur_selections)
                    or buffer.comes_before(best_selections.right.last_pos, cur_selections.right.last_pos)
                then
                    best_selections = cur_selections
                end
            end
        end
    end
    return best_selections
end

return M
