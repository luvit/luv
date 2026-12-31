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

  -- The handler lives in the registry of the Lua state that installed it, so it
  -- only sees the callbacks running on that state: the chunk of a work or
  -- thread callback is loaded on another Lua state, and its errors keep going
  -- to stderr.  These tests only check that the loop is not disturbed.
  test("work callback errors on another Lua state do not stop the loop", function (print, p, expect, uv)
    uv.set_callback_error_handler(function (err) end)

    local work = uv.new_work("this is not lua", expect(function () end))
    uv.queue_work(work)
    uv.run()

    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

  test("thread callback errors on another Lua state do not stop the loop", function (print, p, expect, uv)
    uv.set_callback_error_handler(function (err) end)

    local thread = uv.new_thread("not lua @@@")
    assert(uv.thread_join(thread))

    assert(uv.set_callback_error_handler(nil) ~= nil)
  end)

end)
