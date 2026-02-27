local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
local set_curpos = function(pos)
    vim.api.nvim_win_set_cursor(0, { pos[1], pos[2] - 1 })
end
local set_lines = function(lines)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
end
local check_lines = function(lines)
    assert.are.same(lines, vim.api.nvim_buf_get_lines(0, 0, -1, false))
end

describe("aliases", function()
    before_each(function()
        local bufnr = vim.api.nvim_create_buf(true, true)
        vim.api.nvim_win_set_buf(0, bufnr)
    end)

    it("can be used for deleting delimiter pairs", function()
        set_lines({ [["This 'sentence' has `so many` types of 'quotes' in it"]] })

        set_curpos({ 1, 7 })
        vim.cmd("normal dsqa")
        check_lines({ [["This sentence has `so many` types of 'quotes' in it"]] })

        set_curpos({ 1, 28 })
        vim.cmd("normal dsqa")
        check_lines({ [["This sentence has so many types of 'quotes' in it"]] })

        set_curpos({ 1, 40 })
        vim.cmd("normal dsq")
        check_lines({ [["This sentence has so many types of quotes in it"]] })
        vim.cmd("normal dsq")
        check_lines({ [[This sentence has so many types of quotes in it]] })
    end)

    it("can be used for changing delimiter pairs", function()
        set_lines({ [["This 'sentence' has `so many` types of 'quotes' in it"]] })

        set_curpos({ 1, 7 })
        vim.cmd("normal csqaB")
        check_lines({ [["This {sentence} has `so many` types of 'quotes' in it"]] })

        set_curpos({ 1, 28 })
        vim.cmd("normal csqaa")
        check_lines({ [["This {sentence} has <so many> types of 'quotes' in it"]] })

        set_curpos({ 1, 42 })
        vim.cmd("normal csqr")
        check_lines({ [["This {sentence} has <so many> types of [quotes] in it"]] })
        vim.cmd("normal csqb")
        check_lines({ [[(This {sentence} has <so many> types of [quotes] in it)]] })
    end)

    it("can pick a specific surround when direct-char targets have multiple matches", function()
        set_lines({ [[first "one" and "two"]] })
        set_curpos({ 1, 1 })
        vim.cmd('normal ds"s')
        check_lines({ [[first "one" and two]] })

        set_lines({ [[first 'one' and 'two']] })
        set_curpos({ 1, 1 })
        vim.cmd("normal cs'sb")
        check_lines({ [[first 'one' and (two)]] })

        set_lines({ [[(a) (b)]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal ds)s")
        check_lines({ [[(a) b]] })

        set_lines({ [[f"Incompatible field detected for {record_type.__name__}.{field_name}: "]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal ci{sfoobar" .. esc)
        check_lines({ [[f"Incompatible field detected for {record_type.__name__}.{foobar}: "]] })

        set_lines({ [[f"Incompatible field detected for {record_type.__name__}.{field_name}: "]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal diss")
        check_lines({ [[f"Incompatible field detected for {record_type.__name__}.{}: "]] })

        set_lines({ [[f"Incompatible field detected for {record_type.__name__}.{field_name}: "]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal cassfoobar" .. esc)
        check_lines({ [[f"Incompatible field detected for {record_type.__name__}.foobar: "]] })

        set_lines({ [[f"Incompatible field detected for {record_type.__name__}.{field_name}: "]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal dass")
        check_lines({ [[f"Incompatible field detected for {record_type.__name__}.: "]] })

        set_lines({ [["alpha" 'beta' `gamma`]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal ciqdX" .. esc)
        check_lines({ [["alpha" 'beta' `X`]] })
    end)

    it("falls back to operator-pending textobjects for non-surround targets", function()
        vim.keymap.set("o", "if", "iw", { buffer = 0 })
        vim.keymap.set("o", "af", "aw", { buffer = 0 })

        set_lines({ "foo bar baz" })
        set_curpos({ 1, 5 })
        vim.cmd("normal dif")
        check_lines({ "foo  baz" })

        set_lines({ "foo bar baz" })
        set_curpos({ 1, 5 })
        vim.cmd("normal daf")
        check_lines({ "foo baz" })

        set_lines({ "foo bar baz" })
        set_curpos({ 1, 5 })
        vim.cmd("normal cifXYZ" .. esc)
        check_lines({ "foo XYZ baz" })
    end)

    it("supports yi/ya/vi/va for surround targets with markers", function()
        set_lines({ [[f"Incompatible field detected for {record_type.__name__}.{field_name}: "]] })
        set_curpos({ 1, 1 })
        vim.cmd("normal yi{s")
        assert.are.same("field_name", vim.fn.getreg('"'))

        set_curpos({ 1, 1 })
        vim.cmd("normal ya{s")
        assert.are.same("{field_name}", vim.fn.getreg('"'))

        set_curpos({ 1, 1 })
        vim.cmd("normal vi{sy")
        assert.are.same("field_name", vim.fn.getreg('"'))

        set_curpos({ 1, 1 })
        vim.cmd("normal va{sy")
        assert.are.same("{field_name}", vim.fn.getreg('"'))
    end)

    it("falls back yi/ya/vi/va for non-surround targets", function()
        set_lines({ "foo bar baz" })
        set_curpos({ 1, 5 })
        vim.cmd("normal yiw")
        assert.are.same("bar", vim.fn.getreg('"'))

        set_curpos({ 1, 5 })
        vim.cmd("normal yaw")
        assert.are.same("bar ", vim.fn.getreg('"'))

        set_curpos({ 1, 5 })
        vim.cmd("normal viwy")
        assert.are.same("bar", vim.fn.getreg('"'))

        set_curpos({ 1, 5 })
        vim.cmd("normal vawy")
        assert.are.same("bar ", vim.fn.getreg('"'))
    end)
end)
