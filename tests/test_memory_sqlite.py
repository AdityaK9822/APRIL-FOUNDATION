from april.memory.base import MemoryInput, Turn
from april.memory.sqlite import SQLiteMemory


def test_delete_session_cascades_but_keeps_memory(tmp_path):
    store = SQLiteMemory(tmp_path / "mem.db")
    store.remember(Turn("s1", "user", "hi"))
    store.remember(Turn("s1", "assistant", "hello"))
    store.remember(Turn("s2", "user", "other"))
    store.add_memory(MemoryInput(memory_type="fact", content={"text": "learned"}, session_id="s1"))

    assert store.delete_session("s1") == (2, 1)
    assert store.history("s1") == []
    assert store.session("s1") is None
    assert len(store.history("s2")) == 1
    assert store.recall("learned"), "transcripts go, learned memory stays"
    assert store.delete_session("s1") == (0, 0)


def test_session_metadata_merge_and_archive_filter(tmp_path):
    store = SQLiteMemory(tmp_path / "mem.db")
    store.ensure_session("a")
    store.ensure_session("b")
    store.remember(Turn("a", "user", "hello"))
    store.remember(Turn("b", "user", "stored"))

    assert store.update_session_metadata("a", {"title": "T"}) == {"title": "T"}
    assert store.update_session_metadata("a", {"pinned": True}) == {"title": "T", "pinned": True}
    store.update_session_metadata("b", {"archived": True})

    assert store.update_session_metadata("gone", {"pinned": True}) is None
    assert [row["id"] for row in store.sessions()] == ["a"]
    assert sorted(row["id"] for row in store.sessions(include_archived=True)) == ["a", "b"]

    store.ensure_session("empty")
    assert "empty" not in [row["id"] for row in store.sessions(include_archived=True)]


def test_history_pages_backwards(tmp_path):
    store = SQLiteMemory(tmp_path / "mem.db")
    for index in range(5):
        store.remember(Turn("s", "user", f"m{index}"))

    newest = store.history("s", limit=2)
    assert [row["content"] for row in newest] == ["m3", "m4"]
    older = store.history("s", limit=2, before_id=newest[0]["id"])
    assert [row["content"] for row in older] == ["m1", "m2"]
