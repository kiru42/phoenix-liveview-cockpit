defmodule Cockpit.Brain.RewardsTest do
  use ExUnit.Case, async: true

  alias Cockpit.Brain.Rewards
  import Cockpit.BrainFixture, only: [brain: 0]
  import Cockpit.BrainCopy, except: [brain: 1, brain: 2]

  @monday ~D[2026-12-07]

  test "the wallet counts earnings capped per day minus spending" do
    wallet = Rewards.wallet(brain(), @monday)
    # 10 (done todo) + 5 (check-in) + 10 (private done todo, counted but never shown) - 40 spent
    assert {wallet.karma, wallet.balance} == {25, -15}
    refute Enum.any?(wallet.recent, &(&1.text =~ "Private"))
    assert Rewards.todo_points("1h30", ["F-1"], false) == 30
    assert Rewards.todo_points("3h", [], false) == 30
  end

  test "reward lists price their items" do
    lists = Rewards.lists(brain())
    assert length(lists) == 2
    [jeux | _] = lists
    assert jeux.name == "Loisirs" and jeux.rewards
    assert {Enum.at(jeux.items, 0).karma, Enum.at(jeux.items, 0).text} == {100, "Switch 2 (492€)"}
    assert {Enum.at(jeux.items, 1).price, Enum.at(jeux.items, 2).price} == {232, 40}
    assert Enum.at(jeux.items, 2).done
    assert Rewards.euros("Billet (1 234,50 €)") == 1234.5
  end

  test "list items are added, ticked and moved in the brain" do
    dir = new()
    brain = Cockpit.Brain.new(dir)
    file = "resources/lists/Shopping.md"

    op = fn action, text, n, to, item ->
      %{action: action, text: text, n: n, to: to, item: item}
    end

    {:ok, _} = Rewards.change_list(brain, file, op.("add", "Tea [x]", 0, 0, ""), @monday)
    {:ok, _} = Rewards.change_list(brain, file, op.("toggle", "", 0, 0, "Milk"), @monday)
    {:ok, commit} = Rewards.change_list(brain, file, op.("move", "", 3, 0, "Tea x"), @monday)

    assert read(dir, file) ==
             "# Shopping\n\n- [ ] Tea x\n- [x] Milk [done:: 2026-12-07]\n- [ ] Bread\n- [ ] Eggs\n"

    assert commit.subject == ~s(done: lists: cockpit list "move Tea x to 1")

    assert Rewards.change_list(brain, file, op.("toggle", "", 1, 0, "Bread"), @monday) ==
             {:error, :stale}

    assert Rewards.change_list(brain, Rewards.points_log(), op.("add", "x", 0, 0, ""), @monday) ==
             {:error, :invalid}
  end

  test "goals show their progress and drift" do
    goals = Rewards.goals(brain(), @monday)
    assert length(goals) == 3
    [w1, w2, h1] = goals

    assert {w1.pillar, w1.title, w1.current, w1.target, w1.open, w1.state} ==
             {"Work", "Ship the releases", 1, 4, 1, "ahead"}

    assert w2.paused and w2.state == ""
    assert h1.pillar == "Health" and h1.proposed
  end
end
