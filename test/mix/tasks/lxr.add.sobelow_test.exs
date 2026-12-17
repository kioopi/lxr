defmodule Mix.Tasks.Lxr.Add.SobelowTest do
  use ExUnit.Case, async: true
  import Igniter.Test

  alias Igniter.Project.Deps
  alias Mix.Tasks.Lxr.Add.Sobelow

  @tool {:sobelow, "mix sobelow --exit --skip --private"}

  defp add_sobelow(igniter), do: Igniter.compose_task(igniter, "lxr.add.sobelow", [])

  defp phoenix_project do
    test_project()
    |> Deps.add_dep({:phoenix, "~> 1.8"})
    |> apply_igniter!()
  end

  defp content(igniter, path) do
    igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)
  end

  defp tools(igniter) do
    {config, _binding} = Code.eval_string(content(igniter, ".check.exs"))
    Keyword.fetch!(config, :tools)
  end

  test "it adds sobelow as a dev/test-only dependency" do
    igniter = add_sobelow(test_project())

    assert Deps.get_dep(igniter, :sobelow) ==
             {:ok, ~s({:sobelow, "~> 0.20", only: [:dev, :test], runtime: false})}
  end

  test "it runs sobelow with skip comments and without the update check" do
    assert @tool in tools(add_sobelow(test_project()))
  end

  test "it keeps an existing sobelow tool" do
    igniter =
      test_project(files: %{".check.exs" => ~s([tools: [{:sobelow, "mix sobelow"}]])})
      |> add_sobelow()

    assert {:sobelow, "mix sobelow"} in tools(igniter)
    refute @tool in tools(igniter)
  end

  test "it tells sobelow there is no router without Phoenix" do
    igniter = add_sobelow(test_project())

    assert {[router: :none], _binding} = Code.eval_string(content(igniter, ".sobelow-conf"))
  end

  test "it keeps an existing .sobelow-conf" do
    conf = ~s([ignore: ["Config.HTTPS"]]\n)

    test_project(files: %{".sobelow-conf" => conf})
    |> add_sobelow()
    |> assert_unchanged(".sobelow-conf")
  end

  test "it writes no .sobelow-conf with Phoenix" do
    refute Igniter.exists?(add_sobelow(phoenix_project()), ".sobelow-conf")
  end

  test "it changes nothing when run a second time" do
    test_project()
    |> add_sobelow()
    |> apply_igniter!()
    |> add_sobelow()
    |> assert_unchanged()
  end

  describe "the CSP check on Phoenix routers" do
    @router "lib/test_web/router.ex"

    @browser_router """
    defmodule TestWeb.Router do
      use TestWeb, :router

      pipeline :browser do
        plug :accepts, ["html"]
        plug :put_secure_browser_headers
      end
    end
    """

    @skip """
      # No Content-Security-Policy yet; see `mix help lxr.add.sobelow`.
      # sobelow_skip ["Config.CSP"]
      pipeline :browser do
    """

    defp phoenix_project(files) do
      test_project(files: files)
      |> Deps.add_dep({:phoenix, "~> 1.8"})
      |> apply_igniter!()
    end

    defp csp_notice?(igniter),
      do: Enum.any?(igniter.notices, &(&1 =~ ~s(sobelow_skip ["Config.CSP"])))

    test "it skips the CSP check on the browser pipeline" do
      igniter = add_sobelow(phoenix_project(%{@router => @browser_router}))

      assert content(igniter, @router) =~ @skip
      refute csp_notice?(igniter)
    end

    test "it adds the comment only once" do
      phoenix_project(%{@router => @browser_router})
      |> add_sobelow()
      |> apply_igniter!()
      |> add_sobelow()
      |> assert_unchanged()
    end

    test "it keeps a pipeline that already has a sobelow_skip comment" do
      router =
        String.replace(
          @browser_router,
          "  pipeline :browser",
          ~s(  # sobelow_skip ["Config.CSP", "Config.Headers"]\n  pipeline :browser)
        )

      phoenix_project(%{@router => router})
      |> add_sobelow()
      |> assert_unchanged(@router)
    end

    test "it leaves a pipeline that sets a CSP alone" do
      router =
        String.replace(
          @browser_router,
          "plug :put_secure_browser_headers",
          ~s(plug :put_secure_browser_headers, %{"Content-Security-Policy" => "default-src 'self'"})
        )

      phoenix_project(%{@router => router})
      |> add_sobelow()
      |> assert_unchanged(@router)
    end

    test "it gives no notice for a pipeline without the security headers" do
      api_router = String.replace(@browser_router, "pipeline :browser", "pipeline :api")
      api_router = String.replace(api_router, "    plug :put_secure_browser_headers\n", "")
      igniter = add_sobelow(phoenix_project(%{@router => api_router}))

      assert_unchanged(igniter, @router)
      refute csp_notice?(igniter)
    end

    # sobelow checks every pipeline with `put_secure_browser_headers`,
    # whatever its name.
    test "it comments every pipeline that sets the security headers" do
      router =
        String.replace(@browser_router, "  end\nend", """
          end

          pipeline :admin_html do
            plug :put_secure_browser_headers
          end

          pipeline :api do
            plug :accepts, ["json"]
          end
        end
        """)

      content = content(add_sobelow(phoenix_project(%{@router => router})), @router)

      assert content =~ @skip
      assert content =~ ~s(  # sobelow_skip ["Config.CSP"]\n  pipeline :admin_html do)
      refute content =~ ~s(  # sobelow_skip ["Config.CSP"]\n  pipeline :api do)
    end

    defp with_headers(router \\ @browser_router, args) do
      String.replace(
        router,
        "plug :put_secure_browser_headers",
        "plug :put_secure_browser_headers, " <> args
      )
    end

    test "it skips a CSP that isn't a literal string" do
      router = with_headers(~s|%{"content-security-policy" => csp()}|)

      assert content(add_sobelow(phoenix_project(%{@router => router})), @router) =~ @skip
    end

    test "it skips headers that come from a function call" do
      router = with_headers("headers()")

      assert content(add_sobelow(phoenix_project(%{@router => router})), @router) =~ @skip
    end

    test "it skips headers from an undefined module attribute" do
      router = with_headers("@headers")

      assert content(add_sobelow(phoenix_project(%{@router => router})), @router) =~ @skip
    end

    # sobelow only recognises string keys.
    test "it skips a CSP under an atom key" do
      router = with_headers(~s(%{content_security_policy: "default-src 'self'"}))

      assert content(add_sobelow(phoenix_project(%{@router => router})), @router) =~ @skip
    end

    test "it skips an empty CSP" do
      router = with_headers(~s(%{"content-security-policy" => " "}))

      assert content(add_sobelow(phoenix_project(%{@router => router})), @router) =~ @skip
    end

    test "it reads the headers from a module attribute" do
      with_csp =
        ~s(@headers %{"content-security-policy" => "default-src 'self'"}\n\n  pipeline :browser)

      router =
        with_headers("@headers")
        |> String.replace("pipeline :browser", with_csp)

      phoenix_project(%{@router => router})
      |> add_sobelow()
      |> assert_unchanged(@router)

      without_csp = String.replace(router, ~s("content-security-policy"), ~s("x-frame-options"))

      assert content(add_sobelow(phoenix_project(%{@router => without_csp})), @router) =~ @skip
    end

    test "it adds the CSP skip next to a skip for other checks" do
      router =
        String.replace(
          @browser_router,
          "  pipeline :browser",
          ~s(  # sobelow_skip ["Config.CSRF"]\n  pipeline :browser)
        )

      assert content(add_sobelow(phoenix_project(%{@router => router})), @router) =~
               ~s(# sobelow_skip ["Config.CSRF"]\n) <> @skip
    end

    test "it keeps a pipeline that skips every Config check" do
      router =
        String.replace(
          @browser_router,
          "  pipeline :browser",
          ~s(  # sobelow_skip ["Config"]\n  pipeline :browser)
        )

      phoenix_project(%{@router => router})
      |> add_sobelow()
      |> assert_unchanged(@router)
    end

    test "it explains the comment when there is no router" do
      assert csp_notice?(add_sobelow(phoenix_project(%{})))
    end

    test "it comments every router" do
      admin = "lib/test_web/admin_router.ex"
      admin_router = String.replace(@browser_router, "TestWeb.Router", "TestWeb.AdminRouter")

      igniter =
        add_sobelow(phoenix_project(%{@router => @browser_router, admin => admin_router}))

      assert content(igniter, @router) =~ @skip
      assert content(igniter, admin) =~ @skip
    end
  end

  test "it is installed as a dev/test-only, non-runtime dependency" do
    info = Sobelow.info([], nil)

    assert info.only == [:dev, :test]
    assert info.dep_opts == [runtime: false]
  end

  test "its long docs include the example invocation" do
    assert Sobelow.Docs.long_doc() =~ Sobelow.Docs.example()
  end
end
