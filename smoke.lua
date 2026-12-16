local function test()
    local view = require("diffview.lib").get_current_view()
    assert(vim.wait(4000, function() return view.cur_entry and view.cur_entry.opened end))
    local layout = view.cur_layout
    vim.api.nvim_set_current_win(layout.b.id)
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.cmd("ReviewNote Check wording")
    local previous, mode = vim.wo.statusline, vim.o.laststatus
    vim.cmd("ReviewHelp")
    assert(vim.wo.statusline ~= previous)
    vim.api.nvim_exec_autocmds("CursorMoved", {})
    assert(vim.wo.statusline == previous and vim.o.laststatus == mode)
    for _, name in ipairs(vim.fn.getcompletion("ReviewHelp ", "cmdline")) do
        vim.cmd("ReviewHelp :" .. name)
    end
    vim.api.nvim_exec_autocmds("CmdlineEnter", { pattern = ":" })
    local function palette()
        local seen = {}
        for _, suffix in ipairs({ "Pending", "Pass", "Fail", "NA", "Deferred" }) do
            local color = vim.api.nvim_get_hl(0, { name = "LocalReview" .. suffix }).fg
            assert(color and not seen[color])
            seen[color] = true
        end
    end
    vim.o.background = "light"
    vim.cmd("colorscheme default")
    palette()
    vim.o.background = "dark"
    vim.cmd("colorscheme default")
    palette()
    vim.cmd("ReviewCheck tests pass smoke")
    vim.cmd("ReviewCheck build deferred Waiting for toolchain")
    vim.cmd("ReviewCheck agent not-applicable")
    vim.cmd("ReviewCheck guidelines fail")
    vim.cmd("ReviewStatus")
    for _, pane in ipairs({ layout.a, layout.b }) do
        vim.api.nvim_set_current_win(pane.id)
        local width = vim.api.nvim_win_get_width(pane.id)
        vim.api.nvim_feedkeys("Z", "mx", false)
        assert(vim.api.nvim_win_get_width(pane.id) > width, pane.file.path .. " failed to zoom")
        vim.api.nvim_feedkeys("Z", "mx", false)
        assert(vim.api.nvim_win_get_width(pane.id) == width, "failed to restore pane")
    end
    vim.api.nvim_set_current_win(layout.a.id)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.cmd("ReviewNote base note")
    vim.cmd("ReviewResolve 2")
    vim.cmd("ReviewReopen 2")
    vim.cmd("DiffviewToggleFiles")
    vim.cmd("DiffviewToggleFiles")
    view:next_file()
    assert(vim.wait(4000, function() return view.cur_entry.path == "totals.py" and view.cur_entry.opened end))
    vim.cmd("ReviewJump 1")
    assert(vim.wait(4000, function()
        return vim.api.nvim_get_current_win() == view.cur_layout.b.id
            and view.cur_entry.path == "README.md" and vim.fn.line(".") == 2
    end))
    local marks = vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_get_namespaces()["local-review"], 0, -1, {})
    assert(#marks == 1 and marks[1][2] == 1)
end

local ok, err = xpcall(test, debug.traceback)
if not ok then
    print(err)
    vim.cmd("cquit")
end
vim.cmd("qa!")
