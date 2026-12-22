"""«الشروحات التعليمية» (owner 22-12c): YouTube links, the parts of a video,
the users' lists apart from the marketers', the switch of every list, and a
deleted video gone at once. Real PostgreSQL (fixture socket only)."""
import pytest

from test_partners_engine import S, pg  # noqa: F401  (fixture)


def test_any_youtube_link_gives_the_video_id():
    from app.domain.services import tutorials as T
    for link in ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", "https://youtu.be/dQw4w9WgXcQ?si=abc",
                 "https://m.youtube.com/watch?feature=share&v=dQw4w9WgXcQ&t=30s", "https://youtube.com/shorts/dQw4w9WgXcQ",
                 "https://www.youtube.com/embed/dQw4w9WgXcQ", "https://www.youtube.com/live/dQw4w9WgXcQ",
                 "  dQw4w9WgXcQ "):
        assert T.youtube_id(link) == "dQw4w9WgXcQ", link
    for bad in ("", "https://vimeo.com/123456789", "https://example.com/watch?v=dQw4w9WgXcQ", "javascript:alert(1)",
                "https://youtu.be/short", "dQw4w9WgXcQ<script>"):
        assert T.youtube_id(bad) is None, bad


def test_times_and_parts():
    from app.domain.services import tutorials as T
    assert [T.seconds(x) for x in ("1:05", "01:02:03", "75", 90, " ٢:٣٠ ")] == [65, 3723, 75, 90, 150]
    assert [T.seconds(x) for x in ("", "abc", "1:2:3:4", "-5", True, 999999)] == [None] * 6
    parts = T.clean_chapters([{"t": "2:00", "title_ar": "فواتير الشراء"}, {"t": 0, "title_ar": " فواتير   البيع "},
                              {"t": "2:00", "title_ar": "مكرر"}, {"t": "x", "title_ar": "وقت سيئ"},
                              {"t": 30, "title_ar": ""}, "junk"])
    assert parts == [{"t": 0, "title_ar": "فواتير البيع", "title_en": ""},
                     {"t": 120, "title_ar": "فواتير الشراء", "title_en": ""}]


async def test_lists_switches_and_instant_delete(pg):  # noqa: F811
    from app.domain.services import tutorials as T
    async with S(pg)() as s:
        tree = await T.admin_tree(s)
        assert [x["track"] for x in tree["users"]] == ["personal", "business_mobile", "business_desktop"]
        assert [x["track"] for x in tree["partners"]] == ["personal", "business_mobile", "business_desktop", "partners_app"]
        assert not any(x["enabled"] for a in tree.values() for x in a)          # hidden until switched on

        inv = await T.add_section(s, "users", "business_mobile", "شرح الفواتير", actor="المدير")
        ret = await T.add_section(s, "users", "business_mobile", "شرح المرتجعات")
        pc = await T.add_section(s, "users", "business_desktop", "شرح المطابقة")
        mk = await T.add_section(s, "partners", "partners_app", "شرح تطبيق المسوقين")
        with pytest.raises(T.TutorialError):
            await T.add_section(s, "users", "partners_app", "ليس للمستخدمين")     # marketers only
        with pytest.raises(T.TutorialError):
            await T.add_section(s, "users", "personal", "   ")
        v1 = await T.add_video(s, str(inv.id), {"title_ar": "فواتير البيع والشراء", "about_ar": "من أول فاتورة",
                                                "url": "https://youtu.be/dQw4w9WgXcQ", "duration_sec": "4:30",
                                                "chapters": [{"t": "0:00", "title_ar": "فواتير البيع"},
                                                             {"t": "2:10", "title_ar": "فواتير الشراء"}]})
        v2 = await T.add_video(s, str(inv.id), {"title_ar": "طباعة الفاتورة", "url": "aaaaaaaaaaa"})
        await T.add_video(s, str(pc.id), {"title_ar": "المطابقة", "url": "bbbbbbbbbbb"})
        await T.add_video(s, str(mk.id), {"title_ar": "طلبات التفعيل", "url": "ccccccccccc"})
        for bad in ({"title_ar": "بدون رابط"}, {"title_ar": "رابط سيئ", "url": "https://example.com/x"},
                    {"url": "ddddddddddd"}, {"title_ar": "جزء سيئ", "url": "ddddddddddd", "chapters": [{"t": "x", "title_ar": "y"}]}):
            with pytest.raises(T.TutorialError):
                await T.add_video(s, str(inv.id), bad)

        # Nothing is seen until its list is switched on.
        assert await T.for_viewer(s, "users") == [] and not await T.any_for(s, "partners")
        await T.set_switch(s, "users", "business_mobile", True)
        await T.set_switch(s, "users", "business_desktop", True)
        phone = await T.for_viewer(s, "users", ["personal", "business_mobile"])
        assert [x["track"] for x in phone] == ["business_mobile"]
        # A section with no video yet («شرح المرتجعات») is not shown.
        assert [x["title_ar"] for x in phone[0]["sections"]] == ["شرح الفواتير"]
        vids = phone[0]["sections"][0]["videos"]
        assert [v["title_ar"] for v in vids] == ["فواتير البيع والشراء", "طباعة الفاتورة"]
        assert vids[0]["duration_sec"] == 270 and vids[0]["chapters"][1] == {"t": 130, "title_ar": "فواتير الشراء", "title_en": ""}
        assert vids[0]["thumb"] == "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"
        pcs = await T.for_viewer(s, "users", ["personal", "business_desktop"])
        assert [x["sections"][0]["title_ar"] for x in pcs] == ["شرح المطابقة"]
        # The marketers' lists are their own: the users' switch shows them nothing.
        assert await T.for_viewer(s, "partners") == []
        await T.set_switch(s, "partners", "partners_app", True)
        assert [x["track"] for x in await T.for_viewer(s, "partners")] == ["partners_app"]
        assert "طلبات التفعيل" not in str(await T.for_viewer(s, "users"))

        # The order the administration dragged; a deleted video is gone at once.
        await T.reorder(s, "videos", [str(v2.id), str(v1.id)])
        await T.reorder(s, "sections", [str(ret.id), str(inv.id)])
        with pytest.raises(T.TutorialError):
            await T.reorder(s, "sections", [str(inv.id), str(pc.id)])            # two different lists
        await T.edit_video(s, str(v2.id), {"title_ar": "طباعة الفاتورة ومشاركتها", "chapters": []})
        phone = await T.for_viewer(s, "users", ["business_mobile"])
        assert [v["title_ar"] for v in phone[0]["sections"][0]["videos"]] == ["طباعة الفاتورة ومشاركتها", "فواتير البيع والشراء"]
        await T.delete_video(s, str(v1.id))
        phone = await T.for_viewer(s, "users", ["business_mobile"])
        assert [v["id"] for v in phone[0]["sections"][0]["videos"]] == [str(v2.id)]
        await T.edit_section(s, str(inv.id), {"title_ar": "شرح فواتير البيع"})
        await T.delete_section(s, str(inv.id))
        assert await T.for_viewer(s, "users", ["business_mobile"]) == []
        await T.set_switch(s, "users", "business_desktop", False)
        assert await T.for_viewer(s, "users") == []
        with pytest.raises(T.TutorialError) as e:
            await T.delete_video(s, "not-an-id")
        assert e.value.status == 404


def test_the_administration_route_is_not_swallowed_by_the_marketer_route():
    """«/admin/partners/tutorials» must be registered before the marketers'
    «/admin/partners/{partner_id}» (found on the live trial, 22-12)."""
    from pathlib import Path
    main = (Path(__file__).resolve().parents[2] / "app" / "main.py").read_text(encoding="utf-8")
    assert main.index("app.include_router(tutorials_router") < main.index("app.include_router(admin_partners_router")
