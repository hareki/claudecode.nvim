-- Tests for `provider_opts.rex_zoom`: Claude's Rex block and Neovim's take turns filling the window.
-- Each `rex` run goes to a fake Rex: the test records its argv and answers it.
require("tests.busted_setup")

describe("the rex provider with rex_zoom", function()
  local original_vim
  local runs -- every `rex` run: its argv
  local placement -- of Claude's block: "placed", "detached", or nil when there is none
  local zoomed -- the block zoomed in the window, or nil
  local tempfiles
  local rex

  local config = { split_side = "right", auto_close = true, provider_opts = { rex_zoom = true } }

  local function has_arg(argv, value)
    for _, arg in ipairs(argv) do
      if arg == value then
        return true
      end
    end
    return false
  end

  ---The runs whose argv contains `word` as one element.
  local function runs_with(word)
    local found = {}
    for _, argv in ipairs(runs) do
      if has_arg(argv, word) then
        found[#found + 1] = argv
      end
    end
    return found
  end

  local function answer(argv)
    local command = argv[3]
    if command == "split" then
      placement = "placed"
      return 0, '{"block_ids":["block:claude"]}'
    elseif command == "block" and argv[4] == "inspect" then
      if placement == nil then
        return 1, "", "not found"
      end
      local window = placement == "placed" and '"window:w"' or "null"
      return 0, '{"block":{"block_id":"block:claude","placement":"' .. placement .. '","window_id":' .. window .. "}}"
    elseif command == "window" then
      return 0, '{"window_id":"window:w"' .. (zoomed and (',"zoomed_block_id":"' .. zoomed .. '"') or "") .. "}"
    elseif command == "api" then
      local params = _G.json_decode(argv[8])
      if argv[7] == "session.zoom_block" then
        zoomed = params.zoom and params.block_id or nil
      else
        placement = argv[7] == "session.detach_block" and "detached" or "placed"
      end
    end
    return 0, "", ""
  end

  before_each(function()
    original_vim = _G.vim
    runs, tempfiles = {}, {}
    placement, zoomed = nil, nil
    _G.claudecode_pane_handles = nil

    local jobs = {}
    _G.vim = {
      env = { REX_SESSION = "session:s", REX_BLOCK = "block:nvim", PATH = "/nvim/path" },
      log = { levels = { DEBUG = 0, INFO = 1, WARN = 2, ERROR = 3 } },
      notify = function(msg)
        error("unexpected notification: " .. msg)
      end,
      schedule = function(callback)
        callback()
      end,
      json = { encode = _G.json_encode, decode = _G.json_decode },
      list_extend = function(dst, src)
        for _, v in ipairs(src) do
          dst[#dst + 1] = v
        end
        return dst
      end,
      tbl_keys = function(t)
        local keys = {}
        for k in pairs(t) do
          keys[#keys + 1] = k
        end
        return keys
      end,
      api = {
        nvim_create_augroup = function(name)
          return name
        end,
        nvim_create_autocmd = function() end,
      },
      fn = {
        getcwd = function()
          return "/project"
        end,
        tempname = function()
          local path = os.tmpname()
          tempfiles[#tempfiles + 1] = path
          return path
        end,
        exepath = function(name)
          return name == "claude" and "/bin/claude" or ""
        end,
        executable = function()
          return 1
        end,
        jobstart = function(argv, opts)
          jobs[#jobs + 1] = { argv = argv, opts = opts }
          return #jobs
        end,
        chansend = function() end,
        chanclose = function() end,
        jobwait = function(ids)
          local job = jobs[ids[1]]
          runs[#runs + 1] = job.argv
          local code, stdout, stderr = answer(job.argv)
          job.opts.on_stdout(ids[1], { stdout or "" })
          job.opts.on_stderr(ids[1], { stderr or "" })
          return { code }
        end,
      },
    }

    package.loaded["claudecode.terminal.owned"] = {
      NATIVE_MARK = "claudecode_native_terminal",
      SNACKS_MARK = "claudecode_snacks_terminal",
      stop_other = function()
        return false
      end,
    }
    package.loaded["claudecode.logger"] = {
      debug = function() end,
      info = function() end,
      warn = function() end,
      error = function() end,
    }
    package.loaded["claudecode.terminal.pane"] = nil
    package.loaded["claudecode.terminal.rex"] = nil
    rex = require("claudecode.terminal.rex")
    rex.setup(config)
  end)

  after_each(function()
    _G.vim = original_vim
    _G.claudecode_pane_handles = nil
    for _, name in ipairs({ "logger", "terminal.owned", "terminal.pane", "terminal.rex" }) do
      package.loaded["claudecode." .. name] = nil
    end
    for _, path in ipairs(tempfiles) do
      os.remove(path)
    end
  end)

  it("splits without focus, then zooms the new block", function()
    zoomed = "block:nvim"
    rex.open("claude", {}, config, true)

    assert.is_true(has_arg(runs_with("split")[1], "--focus=false"))
    assert.are.equal("block:claude", zoomed)
    -- The zoom focuses the block itself.
    assert.are.equal(0, #runs_with("focus"))
  end)

  it("leaves Neovim's zoom when it starts Claude without focus", function()
    zoomed = "block:nvim"
    rex.open("claude", {}, config, false)

    assert.is_true(has_arg(runs_with("split")[1], "--focus=false"))
    assert.are.equal("block:nvim", zoomed)
  end)

  it("zooms a running block to focus it, from Neovim's zoom and from the split", function()
    rex.open("claude", {}, config, true)
    zoomed = "block:nvim"
    rex.open("claude", {}, config, true)
    assert.are.equal("block:claude", zoomed)

    zoomed = nil
    rex.focus_toggle("claude", {}, config)
    assert.are.equal("block:claude", zoomed)
    assert.are.equal(1, #runs_with("split"))
    assert.are.equal(0, #runs_with("focus"))
  end)

  it("leaves Neovim's zoom when it shows the block without focus", function()
    rex.open("claude", {}, config, true)
    zoomed = "block:nvim"
    rex.open("claude", {}, config, false)

    assert.are.equal("block:nvim", zoomed)
    assert.are.equal("placed", placement)
  end)

  it("zooms Neovim's block to hide Claude's, which stays in the window", function()
    rex.open("claude", {}, config, true)
    rex.simple_toggle("claude", {}, config)

    assert.are.equal("block:nvim", zoomed)
    assert.are.equal("placed", placement)
    assert.are.equal(0, #runs_with("session.detach_block"))

    rex.simple_toggle("claude", {}, config)
    assert.are.equal("block:claude", zoomed)
  end)

  it("places a detached block beside Neovim again, then zooms it", function()
    rex.open("claude", {}, config, true)
    placement, zoomed = "detached", nil
    rex.open("claude", {}, config, true)

    assert.are.equal("placed", placement)
    assert.are.equal("block:claude", zoomed)
  end)

  it("focuses and detaches as before without the option", function()
    local plain = { split_side = "right", auto_close = true }
    rex.setup(plain)
    rex.open("claude", {}, plain, true)
    assert.is_true(has_arg(runs_with("split")[1], "--focus=true"))
    assert.is_nil(zoomed)

    rex.open("claude", {}, plain, true)
    assert.are.equal(1, #runs_with("focus"))
    rex.simple_toggle("claude", {}, plain)
    assert.are.equal("detached", placement)
  end)
end)
