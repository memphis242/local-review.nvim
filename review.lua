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

local function status()
    local lines = {
        session.branch .. "  " .. session.head,
        session.target .. "  " .. session.tip,
        "Merge base  " .. session.base,
    }
    if #data.moved > 0 then
        table.insert(lines, "Ref changed or unavailable: " .. table.concat(data.moved, ", ")
            .. ". Reopen to review the latest revision.")
    end
    for _, key in ipairs({ "build", "tests", "agent", "guidelines" }) do
        local check = data.checks[key]
        table.insert(lines, ("%-12s %-8s %s %s"):format(key, check.state,
            check.stamp and check.stamp .. " UTC" or "", check.detail or ""))
    end
    for _, note in ipairs(data.notes) do
        local at = note.at
        local location = at == vim.NIL and ("outdated " .. note.path .. ":" .. note.line)
            or (at[1] .. ":" .. at[2])
        table.insert(lines, ("#%d %s%s %s [%s] %s"):format(note.id,
            note.resolved == 1 and "resolved " or "", note.side, location,
            note.origin:sub(1, 10), note.body))
    end
    api.nvim_echo({ { table.concat(lines, "\n") } }, true, {})
end

sync({ action = "status" })
vim.cmd("DiffviewOpen " .. session.base .. ".." .. session.head)
view = require("diffview.lib").get_current_view()
assert(view, "Diffview could not open the pinned comparison")
view.emitter:on("file_open_post", function() render() end)

local function command(name, fn, opts)
    api.nvim_create_user_command("Review" .. name, function(args)
        if require("diffview.lib").get_current_view() ~= view then
            error("Return to the pinned Diffview tab to use :Review" .. name)
        end
        fn(args)
    end, opts or {})
end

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
    if not name then error("Use :ReviewCheck build|tests|agent|guidelines pass|fail|pending [evidence]") end
    sync({ action = "check", name = name, state = state, detail = detail })
    status()
end, { nargs = "+", complete = function(_, line)
    if line:match("^%S+%s+%S+%s+") then return { "pass", "fail", "pending" } end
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

render()
vim.notify(session.branch .. " @ " .. session.head:sub(1, 12)
    .. "  |  :ReviewNote  :ReviewStatus  :ReviewJump  :ReviewCheck")
