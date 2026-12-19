-- Tests for `terminal.get_active_pane()`: the multiplexer pane that a pane provider runs Claude in.
require("tests.busted_setup")
require("tests.mocks.vim")

describe("terminal.get_active_pane", function()
  local terminal

  local function provider(extra)
    local base = {
      setup = function() end,
      open = function() end,
      close = function() end,
      simple_toggle = function() end,
      focus_toggle = function() end,
      get_active_bufnr = function()
        return nil
      end,
      is_available = function()
        return true
      end,
    }
    for name, fn in pairs(extra or {}) do
      base[name] = fn
    end
    return base
  end

  before_each(function()
    package.loaded["claudecode.terminal"] = nil
    package.loaded["claudecode.server.init"] = { state = { port = 12345 } }
    package.loaded["claudecode.logger"] = {
      debug = function() end,
      warn = function() end,
      error = function() end,
    }
    terminal = require("claudecode.terminal")
  end)

  after_each(function()
    package.loaded["claudecode.terminal"] = nil
    package.loaded["claudecode.server.init"] = nil
    package.loaded["claudecode.logger"] = nil
  end)

  it("names the pane of a provider that has one", function()
    terminal.setup({
      provider = provider({
        get_active_pane = function()
          return "block:claude"
        end,
      }),
    }, nil, {})
    assert.are.equal("block:claude", terminal.get_active_pane())
  end)

  it("is nil for a provider that runs Claude in a Neovim buffer", function()
    terminal.setup({ provider = provider() }, nil, {})
    assert.is_nil(terminal.get_active_pane())
  end)
end)

describe("a pane provider's get_active_pane", function()
  local original_vim
  local tempfiles
  local running
  local provider

  before_each(function()
    original_vim = _G.vim
    tempfiles, running = {}, false
    _G.claudecode_pane_handles = nil
    _G.vim = {
      env = {},
      log = { levels = { DEBUG = 0, INFO = 1, WARN = 2, ERROR = 3 } },
      notify = function(msg)
        error("unexpected notification: " .. msg)
      end,
      schedule = function(callback)
        callback()
      end,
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
        exepath = function()
          return ""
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
      warn = function() end,
    }
    package.loaded["claudecode.terminal.pane"] = nil
    provider = require("claudecode.terminal.pane").new({
      name = "fake",
      available = function()
        return true
      end,
      spawn = function()
        running = true
        return "pane:1"
      end,
      status = function()
        return running and "visible" or nil
      end,
      hide = function()
        return true
      end,
      show = function()
        return true
      end,
      focus = function()
        return true
      end,
      close = function()
        running = false
        return true
      end,
      send = function()
        return true
      end,
    })
    provider.setup({})
  end)

  after_each(function()
    _G.vim = original_vim
    _G.claudecode_pane_handles = nil
    for _, name in ipairs({ "logger", "terminal.owned", "terminal.pane" }) do
      package.loaded["claudecode." .. name] = nil
    end
    for _, path in ipairs(tempfiles) do
      os.remove(path)
    end
  end)

  it("names the pane from its start until its close", function()
    assert.is_nil(provider.get_active_pane())
    provider.open("claude", {}, {}, true)
    assert.are.equal("pane:1", provider.get_active_pane())
    provider.close()
    assert.is_nil(provider.get_active_pane())
  end)

  it("still names a pane that closed by itself, until the next call asks about it", function()
    provider.open("claude", {}, {}, true)
    running = false
    assert.are.equal("pane:1", provider.get_active_pane())
    provider.close()
    assert.is_nil(provider.get_active_pane())
  end)
end)
