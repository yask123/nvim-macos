-- Claude, for the parts of Code that write or draw (lessons, answers, the
-- pull request trace). Two ways in, tried in this order:
--   1. the `claude` command (Claude Code), on the login it already has: a
--      Claude subscription covers it, nothing to set up;
--   2. an API key in ANTHROPIC_API_KEY, over HTTPS with curl (billed to the key).
-- Text can stream in as it is written (`stream`), or come back as one value
-- that matches a JSON schema (`json`).

local M = {}

-- Short names for the models; the `claude` command takes them as they are.
M.models = {
  opus = "claude-opus-5-5",
  sonnet = "claude-sonnet-5-5",
}

local function api_model(name)
  return M.models[name] or name
end

--- Which way to Claude there is: "cli", "api" or nil.
function M.engine()
  if vim.env.DOJO_AI == "off" then
    return nil
  end
  if vim.fn.executable("claude") == 1 then
    return "cli"
  end
  if (vim.env.ANTHROPIC_API_KEY or "") ~= "" and vim.fn.executable("curl") == 1 then
    return "api"
  end
  return nil
end

--- Why Claude can't be reached, in plain words (nil when it can).
function M.problem()
  if M.engine() then
    return nil
  end
  return "This needs Claude: install Claude Code (the `claude` command) and sign in once, or set ANTHROPIC_API_KEY."
end

-- What a failed `claude` run means, said plainly.
local function explain(stderr, signal)
  stderr = vim.trim(stderr or "")
  if signal and signal ~= 0 then
    return "Claude took too long and was stopped"
  elseif stderr:find("login") or stderr:find("auth") or stderr:find("401") then
    return "Claude Code isn't signed in. Run `claude` in the terminal (⌘T) once."
  elseif stderr:find("rate") or stderr:find("limit") or stderr:find("429") then
    return "Your Claude usage limit is reached for now. Try again a little later."
  elseif stderr:find("network") or stderr:find("ENOTFOUND") or stderr:find("ECONNREFUSED") then
    return "Can't reach Claude. Are you offline?"
  end
  return stderr ~= "" and (stderr:match("^[^\n]*") or stderr) or "Claude stopped without an answer"
end

local function cli_command(opts, format)
  local cmd = {
    "claude",
    "-p",
    "--model",
    opts.model or "opus",
    "--output-format",
    format,
    "--system-prompt",
    opts.system,
    "--tools",
    "",
    "--strict-mcp-config",
    "--setting-sources",
    "",
    "--disable-slash-commands",
    "--no-session-persistence",
    "--effort",
    opts.effort or "low",
  }
  if format == "stream-json" then
    vim.list_extend(cmd, { "--verbose", "--include-partial-messages" })
  end
  if opts.schema then
    -- A schema can come as JSON text, so its fields keep their order (the
    -- model fills them in that order: a field to think in can come first).
    local schema = type(opts.schema) == "string" and opts.schema or vim.json.encode(opts.schema)
    vim.list_extend(cmd, { "--json-schema", schema })
  end
  return cmd
end

-- A handle the caller can stop; stopping means no callback fires afterwards.
local function handle(job)
  local h = { stopped = false }
  function h.stop()
    h.stopped = true
    if job then
      pcall(function()
        job:kill(15)
      end)
    end
  end
  return h
end

-- Lines of a byte stream, as they complete.
local function line_splitter(on_line)
  local rest = ""
  return function(data)
    if not data then
      if rest ~= "" then
        on_line(rest)
        rest = ""
      end
      return
    end
    rest = rest .. data
    while true do
      local newline = rest:find("\n", 1, true)
      if not newline then
        break
      end
      on_line(rest:sub(1, newline - 1))
      rest = rest:sub(newline + 1)
    end
  end
end

-- The `claude` command, streaming --------------------------------------------

local function cli_stream(opts, on_text, on_done)
  local h
  local text, failure = {}, nil
  local feed = line_splitter(function(line)
    local ok, event = pcall(vim.json.decode, line)
    if not ok or type(event) ~= "table" then
      return
    end
    if event.type == "stream_event" and type(event.event) == "table" then
      local inner = event.event
      if inner.type == "content_block_delta" and type(inner.delta) == "table" and inner.delta.type == "text_delta" then
        local chunk = inner.delta.text or ""
        text[#text + 1] = chunk
        vim.schedule(function()
          if not h.stopped then
            on_text(chunk)
          end
        end)
      end
    elseif event.type == "result" and event.is_error then
      failure = type(event.result) == "string" and event.result or "Claude reported an error"
    end
  end)
  local stderr = {}
  local ok, job = pcall(vim.system, cli_command(opts, "stream-json"), {
    text = true,
    stdin = opts.prompt,
    timeout = opts.timeout or 240000,
    cwd = vim.uv.os_tmpdir(), -- the prompt has what it needs; no project files
    stdout = function(_, data)
      feed(data)
    end,
    stderr = function(_, data)
      if data then
        stderr[#stderr + 1] = data
      end
    end,
  }, function(result)
    feed(nil)
    vim.schedule(function()
      if h.stopped then
        return
      end
      local all = table.concat(text)
      if failure then
        on_done(nil, explain(failure))
      elseif all == "" then
        on_done(nil, explain(table.concat(stderr), result.signal))
      else
        on_done(all)
      end
    end)
  end)
  h = handle(ok and job or nil)
  if not ok then
    vim.schedule(function()
      on_done(nil, tostring(job))
    end)
  end
  return h
end

local function cli_json(opts, callback)
  local h
  local ok, job = pcall(
    vim.system,
    cli_command(opts, "json"),
    { text = true, stdin = opts.prompt, timeout = opts.timeout or 150000, cwd = vim.uv.os_tmpdir() },
    function(result)
      vim.schedule(function()
        if h.stopped then
          return
        end
        local decoded, data = pcall(vim.json.decode, result.stdout or "")
        local final = decoded and data or nil
        if decoded and vim.islist(data) then
          final = nil
          for _, event in ipairs(data) do
            if type(event) == "table" and event.type == "result" then
              final = event
            end
          end
        end
        if type(final) ~= "table" then
          return callback(nil, explain(result.stderr, result.signal))
        end
        if final.is_error then
          return callback(nil, explain(type(final.result) == "string" and final.result or ""))
        end
        if type(final.structured_output) == "table" then
          return callback(final.structured_output)
        end
        local parsed, value = pcall(vim.json.decode, final.result or "")
        if parsed and type(value) == "table" then
          return callback(value)
        end
        callback(nil, "Claude's answer wasn't in the shape asked for")
      end)
    end
  )
  h = handle(ok and job or nil)
  if not ok then
    vim.schedule(function()
      callback(nil, tostring(job))
    end)
  end
  return h
end

-- The API, with a key -------------------------------------------------------------

local function api_request(body, stream, on_line, on_exit)
  local data_file = vim.fn.tempname()
  local file = assert(io.open(data_file, "w"))
  local text = vim.json.encode(body)
  local schema = vim.tbl_get(body, "output_config", "format", "schema")
  if type(schema) == "string" then
    -- JSON text, spliced in as it is (see cli_command).
    text = text:gsub(vim.pesc(vim.json.encode(schema)), function()
      return schema
    end, 1)
  end
  file:write(text)
  file:close()
  local cmd = {
    "curl",
    "--silent",
    "--show-error",
    "--max-time",
    "240",
    "https://api.anthropic.com/v1/messages",
    "-H",
    "content-type: application/json",
    "-H",
    "anthropic-version: 2026-10-21",
    "-H",
    "anthropic-beta: server-side-fallback-2026-07-01",
    "-H",
    "@-", -- the key travels on stdin, never in the argument list
    "--data-binary",
    "@" .. data_file,
  }
  if stream then
    table.insert(cmd, 2, "--no-buffer")
  end
  local feed = line_splitter(on_line)
  return pcall(vim.system, cmd, {
    text = true,
    stdin = "x-api-key: " .. vim.env.ANTHROPIC_API_KEY .. "\n",
    stdout = function(_, chunk)
      feed(chunk)
    end,
  }, function(result)
    feed(nil)
    os.remove(data_file)
    on_exit(result)
  end)
end

local function api_error(response)
  local kind = vim.tbl_get(response, "error", "type") or ""
  if kind == "authentication_error" then
    return "The key in ANTHROPIC_API_KEY was refused"
  elseif kind == "rate_limit_error" or kind == "overloaded_error" then
    return "Claude is busy right now. Try again in a moment."
  end
  return vim.tbl_get(response, "error", "message") or "Claude reported an error"
end

local function api_stream(opts, on_text, on_done)
  local h
  local text, failure, raw = {}, nil, {}
  local ok, job = api_request(
    {
      model = api_model(opts.model or "opus"),
      max_tokens = 16000,
      stream = true,
      system = opts.system,
      messages = { { role = "user", content = opts.prompt } },
      output_config = { effort = opts.effort or "low" },
      fallbacks = "default", -- a declined request is retried on a fallback model in the same call
    },
    true,
    function(line)
      raw[#raw + 1] = line
      local payload = line:match("^data:%s*(.+)$")
      if not payload then
        return
      end
      local decoded, event = pcall(vim.json.decode, payload)
      if not decoded or type(event) ~= "table" then
        return
      end
      if event.type == "content_block_delta" and vim.tbl_get(event, "delta", "type") == "text_delta" then
        local chunk = event.delta.text or ""
        text[#text + 1] = chunk
        vim.schedule(function()
          if not h.stopped then
            on_text(chunk)
          end
        end)
      elseif event.type == "message_delta" and vim.tbl_get(event, "delta", "stop_reason") == "refusal" then
        failure = "Claude declined to answer that"
      elseif event.type == "error" then
        failure = api_error(event)
      end
    end,
    function(result)
      vim.schedule(function()
        if h.stopped then
          return
        end
        if failure then
          return on_done(nil, failure)
        end
        local all = table.concat(text)
        if all ~= "" then
          return on_done(all)
        end
        local decoded, response = pcall(vim.json.decode, table.concat(raw, "\n"))
        if decoded and type(response) == "table" and response.type == "error" then
          return on_done(nil, api_error(response))
        end
        on_done(nil, result.code ~= 0 and "Can't reach Claude. Are you offline?" or "Claude stopped without an answer")
      end)
    end
  )
  h = handle(ok and job or nil)
  if not ok then
    vim.schedule(function()
      on_done(nil, tostring(job))
    end)
  end
  return h
end

local function api_json(opts, callback)
  local h
  local raw = {}
  local ok, job = api_request(
    {
      model = api_model(opts.model or "sonnet"),
      max_tokens = 16000,
      system = opts.system,
      messages = { { role = "user", content = opts.prompt } },
      output_config = { effort = opts.effort or "low", format = { type = "json_schema", schema = opts.schema } },
      fallbacks = "default",
    },
    false,
    function(line)
      raw[#raw + 1] = line
    end,
    function(result)
      vim.schedule(function()
        if h.stopped then
          return
        end
        if result.code ~= 0 then
          return callback(nil, "Can't reach Claude. Are you offline?")
        end
        local decoded, response = pcall(vim.json.decode, table.concat(raw, "\n"))
        if not decoded or type(response) ~= "table" then
          return callback(nil, "Claude's answer couldn't be read")
        end
        if response.type == "error" then
          return callback(nil, api_error(response))
        end
        if response.stop_reason == "refusal" then
          return callback(nil, "Claude declined to answer that")
        elseif response.stop_reason == "max_tokens" then
          return callback(nil, "The answer was cut short")
        end
        for _, block in ipairs(type(response.content) == "table" and response.content or {}) do
          if type(block) == "table" and block.type == "text" then
            local parsed, value = pcall(vim.json.decode, block.text or "")
            if parsed and type(value) == "table" then
              return callback(value)
            end
          end
        end
        callback(nil, "Claude's answer wasn't in the shape asked for")
      end)
    end
  )
  h = handle(ok and job or nil)
  if not ok then
    vim.schedule(function()
      callback(nil, tostring(job))
    end)
  end
  return h
end

-- In both directions ---------------------------------------------------------------

---@class dojo.ai.Request
---@field system string
---@field prompt string
---@field model? string  "opus" (default for text), "sonnet" (default for JSON) or a full model id
---@field effort? string "low" by default
---@field schema? table   for `json`
---@field timeout? integer milliseconds

--- Text as Claude writes it. `on_text(chunk)` for each piece, then
--- `on_done(text)` or `on_done(nil, problem)`. Returns a handle with :stop().
---@param opts dojo.ai.Request
function M.stream(opts, on_text, on_done)
  local engine = M.engine()
  if not engine then
    vim.schedule(function()
      on_done(nil, M.problem())
    end)
    return handle(nil)
  end
  return (engine == "cli" and cli_stream or api_stream)(opts, on_text, on_done)
end

--- One value matching `opts.schema`. `callback(value)` or `callback(nil, problem)`.
---@param opts dojo.ai.Request
function M.json(opts, callback)
  local engine = M.engine()
  if not engine then
    vim.schedule(function()
      callback(nil, M.problem())
    end)
    return handle(nil)
  end
  opts.model = opts.model or "sonnet"
  return (engine == "cli" and cli_json or api_json)(opts, callback)
end

return M
