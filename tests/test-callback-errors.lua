return require('lib/tap')(function (test)

  -- An error raised inside a callback used to be printed to stderr only, so it
  -- was invisible to the Lua side.  These tests cover the handler installed
  -- with uv.set_callback_error_handler().

  test("callback error handler", function (print, p, expect, uv)
    assert(uv.set_callback_error_handler(nil) == nil, "no handler installed yet")

    local got
    uv.set_callback_error_handler(function (err)
      got = err
    end)

    local timer = uv.new_timer()
    uv.timer_start(timer, 1, 0, function ()
      uv.close(timer)
      error("boom")
    end)
    uv.run()

    p(got)
    assert(type(got) == "string")
    assert(got:find("boom", 1, true), "the handler receives the error message")
    assert(got:find("stack traceback", 1, true), "with the usual traceback")

    -- The handler is returned when another one is installed, and passing nil
    -- uninstalls the current one.
    local old = uv.set_callback_error_handler(function () end)
    assert(type(old) == "function")
    assert(uv.set_callback_error_handler(nil) ~= nil)
    assert(uv.set_callback_error_handler(nil) == nil)
  end)

  test("callback error handler keeps the error object intact", function (print, p, expect, uv)
    local got
    uv.set_callback_error_handler(function (err)
      got = err
    end)

    local timer = uv.new_timer()
    uv.timer_start(timer, 1, 0, function ()
      uv.close(timer)
      error({ code = 7 })
    end)
    uv.run()

    assert(type(got) == "table", "non-string errors are not stringified")
    assert(got.code == 7)

    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

  test("without a callback error handler the loop keeps running", function (print, p, expect, uv)
    assert(uv.set_callback_error_handler(nil) == nil)

    local timer = uv.new_timer()
    uv.timer_start(timer, 1, 0, function ()
      uv.close(timer)
      error("boom") -- Reported to stderr, like luv always did
    end)

    local next_timer = uv.new_timer()
    uv.timer_start(next_timer, 20, 0, expect(function ()
      uv.close(next_timer)
    end))
    uv.run()
  end)

  test("a failing callback error handler falls back to the default report", function (print, p, expect, uv)
    local calls = 0
    uv.set_callback_error_handler(function (err)
      calls = calls + 1
      error("the handler fails too")
    end)

    local timer = uv.new_timer()
    uv.timer_start(timer, 1, 0, function ()
      uv.close(timer)
      error("boom")
    end)
    uv.run()

    assert(calls == 1, "the handler is not called recursively")
    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

  test("a non callable callback error handler is rejected", function (print, p, expect, uv)
    assert(not pcall(uv.set_callback_error_handler, 42))
    assert(uv.set_callback_error_handler(nil) == nil)
  end)

  -- A work or thread callback runs on another lua_State, which may even run on
  -- another thread, so its error cannot be handed over there: it is carried
  -- over to the main state, which is where the handler lives.
  test("work callback errors reach the handler of the main state", function (print, p, expect, uv)
    local got
    uv.set_callback_error_handler(function (err)
      got = err
    end)

    local work = uv.new_work(function ()
      error("boom in work")
    end, expect(function () end))
    uv.queue_work(work)
    uv.run()

    p(got)
    assert(type(got) == "string", "the handler is called with the error message")
    assert(got:find("boom in work", 1, true), "with the message of the work callback")

    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

  test("thread callback errors reach the handler of the main state", function (print, p, expect, uv)
    local got
    uv.set_callback_error_handler(function (err)
      got = err
    end)

    local thread = uv.new_thread(function ()
      error("boom in thread")
    end)
    assert(uv.thread_join(thread))
    uv.run() -- the error is reported from the main loop

    p(got)
    assert(type(got) == "string", "the handler is called with the error message")
    assert(got:find("boom in thread", 1, true), "with the message of the thread entry")

    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

  test("a work or thread chunk that does not compile reaches the handler too", function (print, p, expect, uv)
    local got = {}
    uv.set_callback_error_handler(function (err)
      got[#got + 1] = err
    end)

    local work = uv.new_work("this is not lua", expect(function () end))
    uv.queue_work(work)
    local thread = uv.new_thread("not lua @@@")
    assert(uv.thread_join(thread))
    uv.run()

    p(got)
    assert(#got == 2)
    -- The work and the thread error are delivered by two different async
    -- notifications, so they arrive in either order, and the wording of a
    -- syntax error is engine specific ("syntax error" in Lua, "unexpected
    -- symbol" in LuaJIT).  Only check which chunk luv failed to load.
    local seen = {}
    for _, err in ipairs(got) do
      local name = err:match("^([%a_]+:1:)")
      assert(name, "the error names the chunk it failed to load")
      assert(not seen[name], "each chunk is reported once")
      seen[name] = true
    end
    assert(seen["pool:1:"], "the work chunk load error")
    assert(seen["thread:1:"], "the thread chunk load error")

    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

  test("without a callback error handler work and thread errors keep going to stderr", function (print, p, expect, uv)
    assert(uv.set_callback_error_handler(nil) == nil)

    local work = uv.new_work(function ()
      error("boom in work")
    end, expect(function (err)
      -- Reported on stderr, like luv always did, and also handed to the
      -- after_work callback, which used to receive nothing at all.
      assert(type(err) == "string")
      assert(err:find("boom in work", 1, true))
    end))
    uv.queue_work(work)

    local thread = uv.new_thread(function ()
      error("boom in thread")
    end)
    uv.thread_join(thread)
    uv.run()
  end)

end)
