local api = vim.api
local session = vim.json.decode(vim.env.LOCAL_REVIEW_SESSION)
local helper = vim.env.LOCAL_REVIEW_HOME .. "/git-local-review"
vim.env.LOCAL_REVIEW_SESSION = nil
vim.env.LOCAL_REVIEW_HOME = nil
local ns = api.nvim_create_namespace("local-review")
local data, view
local sides = { a = "base", b = "head" }

local function sync(request)
    local result = vim.system({ helper, "--rpc" }, {
        stdin = vim.json.encode({ session, request }), text = true,
    }):wait()
    if result.code ~= 0 then
        error("Review database update failed. Check :messages and :ReviewStatus. " .. result.stderr)
    end
    data = vim.json.decode(result.stdout)
end

local function valid(win)
    return win and win.file and not win.file.nulled and not win.file.binary
        and win.id and api.nvim_win_is_valid(win.id)
        and api.nvim_win_get_buf(win.id) == win.file.bufnr
end

local function render()
    for symbol, side in pairs(sides) do
        local win = view.cur_layout[symbol]
        if valid(win) then
            local buf = win.file.bufnr
            api.nvim_buf_clear_namespace(buf, ns, 0, -1)
            for _, note in ipairs(data.notes) do
                if note.resolved == 0 and note.side == side and note.at ~= vim.NIL
                    and note.at[1] == win.file.path then
                    api.nvim_buf_set_extmark(buf, ns, note.at[2] - 1, 0, {
                        virt_text = { { ("  #%d %s"):format(note.id, note.body), "DiagnosticInfo" } },
                    })
                end
            end
        end
    end
end

local states = { "pending", "pass", "fail", "not-applicable", "deferred" }
local colors = {
    pending = { "LocalReviewPending", "#f4d35e", "#806300", 221, 94 },
    pass = { "LocalReviewPass", "#79d68b", "#18723a", 113, 28 },
    fail = { "LocalReviewFail", "#ff7676", "#b82130", 203, 124 },
    ["not-applicable"] = { "LocalReviewNA", "#929292", "#707070", 246, 242 },
    deferred = { "LocalReviewDeferred", "#ffa052", "#ad4900", 208, 130 },
}

local function highlights()
    local index = vim.o.background == "light" and 3 or 2
    for _, color in pairs(colors) do
        api.nvim_set_hl(0, color[1], { fg = color[index], ctermfg = color[index + 2] })
    end
end

api.nvim_create_autocmd("ColorScheme", { callback = highlights })
api.nvim_create_autocmd("OptionSet", { pattern = "background", callback = highlights })
highlights()

local function status()
    local chunks = {
        { session.branch .. "  " .. session.head },
        { "\n" .. session.target .. "  " .. session.tip },
        { "\nMerge base  " .. session.base },
    }
    if #data.moved > 0 then
        table.insert(chunks, { "\nRef changed or unavailable: " .. table.concat(data.moved, ", ")
            .. ". Reopen to review the latest revision.", "WarningMsg" })
    end
    for _, key in ipairs({ "build", "tests", "agent", "guidelines" }) do
        local check = data.checks[key]
        table.insert(chunks, { ("\n%-12s "):format(key) })
        table.insert(chunks, { check.state, colors[check.state][1] })
        if check.stamp then
            table.insert(chunks, { string.rep(" ", 15 - #check.state)
                .. check.stamp .. " UTC " .. check.detail })
        end
    end
    for _, note in ipairs(data.notes) do
        local at = note.at
        local location = at == vim.NIL and ("outdated " .. note.path .. ":" .. note.line)
            or (at[1] .. ":" .. at[2])
        table.insert(chunks, { ("\n#%d %s%s %s [%s] %s"):format(note.id,
            note.resolved == 1 and "resolved " or "", note.side, location,
            note.origin:sub(1, 10), note.body) })
    end
    api.nvim_echo(chunks, true, {})
end

sync({ action = "status" })
vim.cmd("DiffviewOpen " .. session.base .. ".." .. session.head)
view = require("diffview.lib").get_current_view()
assert(view, "Diffview could not open the pinned comparison")
local zoom
local function restore()
    if not zoom then return end
    local saved = zoom
    zoom = nil
    if api.nvim_win_is_valid(saved.peer) then
        api.nvim_win_set_width(saved.peer, saved.width)
    end
end

local function toggle_zoom()
    if zoom then return restore() end
    local layout = view.cur_layout
    local current = api.nvim_get_current_win()
    if current ~= layout.a.id and current ~= layout.b.id then return end
    local peer = current == layout.a.id and layout.b.id or layout.a.id
    zoom = { peer = peer, width = api.nvim_win_get_width(peer) }
    api.nvim_win_set_width(peer, math.max(1, vim.o.winminwidth))
end

local function attach()
    for symbol in pairs(sides) do
        local win = view.cur_layout[symbol]
        if win and win.id and api.nvim_win_is_valid(win.id) then
            vim.keymap.set("n", "Z", toggle_zoom, {
                buffer = api.nvim_win_get_buf(win.id), nowait = true, desc = "Toggle review pane zoom",
            })
        end
    end
    render()
end

api.nvim_create_autocmd("WinLeave", { callback = restore })
view.emitter:on("file_open_pre", restore)
view.emitter:on("file_open_post", attach)

local help = {
    Note = { "Comment on the current diff line.", "ReviewNote Handle empty input" },
    Status = { "Refresh checks, revisions and notes.", "ReviewStatus" },
    Resolve = { "Mark a note resolved by number.", "ReviewResolve 2" },
    Reopen = { "Reopen a resolved note.", "ReviewReopen 2" },
    Jump = { "Go to a note in the diff.", "ReviewJump 2" },
    Check = { "Record build, tests, agent or guidelines (" .. table.concat(states, ", ") .. ").",
        "ReviewCheck tests deferred Waiting for hardware" },
    Help = { "List commands or explain one command.", "ReviewHelp ReviewCheck" },
}
local names = {}
for name in pairs(help) do table.insert(names, "Review" .. name) end
table.sort(names)

local function command(name, fn, opts)
    opts = opts or {}
    opts.desc = help[name][1]
    api.nvim_create_user_command("Review" .. name, function(args)
        if require("diffview.lib").get_current_view() ~= view then
            error("Return to the pinned Diffview tab to use :Review" .. name)
        end
        fn(args)
    end, opts)
end

local dismiss_help
local function show_help(message)
    if dismiss_help then dismiss_help() end
    local win = api.nvim_get_current_win()
    local previous, mode = vim.wo[win].statusline, vim.o.laststatus
    local group = api.nvim_create_augroup("LocalReviewHelp", { clear = true })
    dismiss_help = function()
        api.nvim_clear_autocmds({ group = group })
        if api.nvim_win_is_valid(win) and vim.wo[win].statusline == message then
            vim.wo[win].statusline = previous
        end
        if vim.o.laststatus == 3 then vim.o.laststatus = mode end
        dismiss_help = nil
    end
    vim.o.laststatus = 3
    vim.wo[win].statusline = message
    api.nvim_create_autocmd({ "CursorMoved", "WinLeave", "CmdlineEnter", "InsertEnter" },
        { group = group, callback = dismiss_help })
    if vim.fn.strdisplaywidth(message) >= vim.o.columns then
        api.nvim_echo({ { message } }, true, {})
    end
end

command("Help", function(args)
    if args.args == "" then
        show_help(":" .. table.concat(names, "  :") .. "  |  Z toggle zoom")
        return
    end
    local name = args.args:gsub("^:", ""):gsub("^Review", "")
    local entry = help[name]
    if not entry then error("Unknown command " .. args.args .. ". See :ReviewHelp") end
    show_help(entry[1] .. "  Example :" .. entry[2])
end, { nargs = "?", complete = function() return names end })

command("Note", function(args)
    for symbol, side in pairs(sides) do
        local win = view.cur_layout[symbol]
        if valid(win) and win.id == api.nvim_get_current_win() then
            sync({ action = "note", side = side, path = win.file.path,
                line = api.nvim_win_get_cursor(win.id)[1], text = args.args })
            render()
            return
        end
    end
    error("Place the cursor on a text line in either diff pane")
end, { nargs = "+" })

command("Status", function()
    sync({ action = "status" })
    render()
    status()
end)

for _, action in ipairs({ "Resolve", "Reopen" }) do
    command(action, function(args)
        sync({ action = action:lower(), id = assert(tonumber(args.args), "Enter a note number") })
        render()
        status()
    end, { nargs = 1 })
end

command("Check", function(args)
    local name, state, detail = args.args:match("^(%S+)%s+(%S+)%s*(.*)$")
    if not name then error("Use :ReviewCheck build|tests|agent|guidelines " .. table.concat(states, "|") .. " [evidence]") end
    sync({ action = "check", name = name, state = state, detail = detail })
    status()
end, { nargs = "+", complete = function(_, line)
    if line:match("^%S+%s+%S+%s+%S+%s+") then return {} end
    if line:match("^%S+%s+%S+%s+") then return states end
    return { "build", "tests", "agent", "guidelines" }
end })

command("Jump", function(args)
    for _, note in ipairs(data.notes) do
        if note.id == tonumber(args.args) and note.at ~= vim.NIL then
            local symbol = note.side == "base" and "a" or "b"
            for _, entry in view.files:iter() do
                if entry.layout[symbol].file.path == note.at[1] then
                    view.emitter:once("file_open_post", function(_, opened)
                        if opened ~= entry then return end
                        local win = view.cur_layout[symbol]
                        if valid(win) then
                            api.nvim_set_current_win(win.id)
                            api.nvim_win_set_cursor(win.id, { note.at[2], 0 })
                            vim.cmd("normal! zv")
                        end
                    end)
                    view:set_file(entry, false, true)
                    return
                end
            end
        end
    end
    error("Note is missing, outdated or outside this diff. See :ReviewStatus")
end, { nargs = 1 })

if view.cur_entry and view.cur_entry.opened then attach() end
vim.notify(session.branch .. " @ " .. session.head:sub(1, 12)
    .. "  |  :ReviewHelp  :ReviewStatus  Z toggle zoom")
