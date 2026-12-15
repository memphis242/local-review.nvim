local function test()
    local view = require("diffview.lib").get_current_view()
    assert(vim.wait(4000, function() return view.cur_entry and view.cur_entry.opened end))
    local layout = view.cur_layout
    vim.api.nvim_set_current_win(layout.b.id)
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.cmd("ReviewNote Check wording")
    vim.cmd("ReviewCheck tests pass smoke")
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
