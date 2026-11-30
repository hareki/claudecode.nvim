-- luacheck: globals expect
require("tests.busted_setup")

-- nvim-tree gives a symlink, to a file or a directory, `type = "link"` with the link's own path
-- in `absolute_path` (nvim-tree.node.file-link, nvim-tree.node.directory-link)
describe("nvim-tree symlink nodes", function()
  local LINK_PATH = "/Users/test/project/.stylua.toml"

  local integrations
  local visual_commands

  local function link_node()
    return { type = "link", absolute_path = LINK_PATH, link_to = "/Users/test/shared/.stylua.toml" }
  end

  local function mock_nvim_tree(node, marks)
    package.loaded["nvim-tree.api"] = {
      tree = {
        get_node_under_cursor = function()
          return node
        end,
      },
      marks = {
        list = function()
          return marks or {}
        end,
      },
    }
  end

  before_each(function()
    package.loaded["claudecode.integrations"] = nil
    package.loaded["claudecode.visual_commands"] = nil
    package.loaded["claudecode.logger"] = {
      debug = function() end,
      warn = function() end,
      error = function() end,
    }

    _G.vim = {
      fn = {
        mode = function()
          return "n"
        end,
      },
      api = {
        nvim_get_current_buf = function()
          return 1
        end,
        nvim_buf_get_lines = function()
          return { "  .stylua.toml" }
        end,
        nvim_win_set_cursor = function() end,
      },
      bo = { filetype = "NvimTree" },
    }

    integrations = require("claudecode.integrations")
    visual_commands = require("claudecode.visual_commands")
  end)

  after_each(function()
    package.loaded["nvim-tree.api"] = nil
  end)

  it("adds the link under the cursor", function()
    mock_nvim_tree(link_node())

    local files, err = integrations._get_nvim_tree_selection()

    expect(err).to_be_nil()
    expect(#files).to_be(1)
    expect(files[1]).to_be(LINK_PATH)
  end)

  it("adds marked links", function()
    mock_nvim_tree(nil, { link_node(), { type = "file", absolute_path = "/Users/test/project/init.lua" } })

    local files, err = integrations._get_nvim_tree_selection()

    expect(err).to_be_nil()
    expect(#files).to_be(2)
    expect(files[1]).to_be(LINK_PATH)
    expect(files[2]).to_be("/Users/test/project/init.lua")
  end)

  it("adds links in a visual selection", function()
    mock_nvim_tree(link_node())

    local files, err = visual_commands.get_files_from_visual_selection({
      tree_state = package.loaded["nvim-tree.api"],
      tree_type = "nvim-tree",
      start_pos = 1,
      end_pos = 1,
    })

    expect(err).to_be_nil()
    expect(#files).to_be(1)
    expect(files[1]).to_be(LINK_PATH)
  end)
end)
