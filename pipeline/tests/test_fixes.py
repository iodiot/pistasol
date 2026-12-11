import json

import pytest

from padelpack.fixes import apply_fix, parse_fix

FIX = {
    "pista_sol_fix": 1, "app": "1.0.1 (15)", "ios": "27.2", "language": "uk", "city": "barcelona", "pack": "20261211.5",
    "court": "way/8", "court_number": "8", "club": "way/1", "club_name": "Club", "lon": 2.1, "lat": 41.4, "bearing_deg": 139,
    "court_changes": {}, "club_changes": {}, "comment": "",
}


def fix(**changes):
    return {**FIX, **changes}


def mail(data, before="Hi!\n\nThe number is wrong.\n\n", after="\n\nSent from my iPhone"):
    return (before + "--- Pista Sol data, please leave as it is ---\n" + json.dumps(data, indent=2, ensure_ascii=False)
            + "\n--- end ---" + after)


def change(to, was=None):
    return {"from": was, "to": to}


def test_the_data_is_found_in_the_mail():
    assert parse_fix(mail(FIX)) == FIX


def test_a_mail_program_may_quote_and_break_the_data():
    data = fix(comment="a long comment")
    quoted = "\n".join("> " + line for line in mail(data).replace("a long comment", "a long\n comment").split("\n"))
    assert parse_fix(quoted)["court"] == "way/8"
    # plain text from a rich mail: hard spaces and curly quotes
    assert parse_fix(mail(data).replace("  ", "  ").replace('"way/8"', "“way/8”"))["court"] == "way/8"


def test_anything_else_is_refused():
    for text in ("no data here", mail({"pista_sol_fix": 2}), mail(fix(city="../../etc")), mail(fix(court="x\"y")),
                 mail(fix(court_changes={"polygon": change([1])})), mail(fix(club_changes={"note": change("hi")}))):
        with pytest.raises(ValueError):
            parse_fix(text)
    for field, value in {"bearing_deg": 400, "indoor": "yes", "number": "12345", "lon": 99, "access": "everyone"}.items():
        with pytest.raises(ValueError, match=field):
            parse_fix(mail(fix(court_changes={field: change(value)})))
    for field, value in {"courts_total": 2.5, "showers": "yes", "website": "javascript:alert(1)", "name": "x" * 300}.items():
        with pytest.raises(ValueError, match=field):
            parse_fix(mail(fix(club_changes={field: change(value)})))


def test_changes_go_to_the_court_and_the_club():
    overrides = {"courts": {"way/8": {"lit": True}}, "clubs": {"way/1": {"phone": "1"}}}
    out, notes = apply_fix(overrides, fix(court_changes={"number": change("5", "8"), "indoor": change(True, False)},
                                          club_changes={"showers": change(True), "phone": change("+34 1", "1")}))
    assert out["courts"]["way/8"] == {"lit": True, "number": "5", "indoor": True}
    assert out["clubs"]["way/1"] == {"phone": "+34 1", "showers": True}
    assert overrides["courts"]["way/8"] == {"lit": True}      # the caller's are left alone
    assert notes == []


def test_a_court_added_by_hand_is_changed_where_it_was_added():
    overrides = {"add_courts": {"way/8": {"lon": 2.1, "lat": 41.4, "bearing_deg": 139}}}
    out, _ = apply_fix(overrides, fix(court_changes={"bearing_deg": change(50, 139), "lon": change(2.2, 2.1)}))
    assert out["add_courts"]["way/8"] == {"lon": 2.2, "lat": 41.4, "bearing_deg": 50.6}   # from true north to the grid's
    assert "courts" not in out


def test_a_mapped_court_that_was_moved_is_replaced():
    # its shape is the map's: the map's court is hidden and one is placed by hand
    out, _ = apply_fix({}, fix(court_changes={"lon": change(2.2, 2.1), "number": change("5", "8")}))
    assert out["hide"] == ["way/8"]
    assert out["add_courts"] == {"fix/way/8": {"club": "way/1", "lon": 2.2, "lat": 41.4, "bearing_deg": 139.6, "number": "5"}}


def test_a_moved_court_keeps_what_was_known_of_it():
    now = {"covered": True, "indoor": False, "lit": True, "access": None, "number_estimated": True}
    moved = {"lon": change(2.2, 2.1), "lit": change(False, True)}
    out, _ = apply_fix({}, fix(court_changes=moved, court_now=now))
    entry = out["add_courts"]["fix/way/8"]
    assert entry["covered"] is True and entry["lit"] is False and "access" not in entry
    assert "number" not in entry                              # a guessed number stays a guess
    out, _ = apply_fix({}, fix(court_changes=moved, court_now=now | {"number_estimated": False}))
    assert out["add_courts"]["fix/way/8"]["number"] == "8"
    assert parse_fix(mail(fix(court_now={"access": "customers"})))
    with pytest.raises(ValueError, match="lit"):
        parse_fix(mail(fix(court_now={"lit": "yes"})))


def test_a_court_that_is_not_there_is_hidden():
    out, _ = apply_fix({"hide": ["a"]}, fix(court_changes={"hide": change(True, False)}))
    assert out["hide"] == ["a", "way/8"]
    out, _ = apply_fix({"add_courts": {"way/8": {}, "b": {}}}, fix(court_changes={"hide": change(True, False)}))
    assert out["add_courts"] == {"b": {}} and "hide" not in out


def test_what_needs_a_person_is_said_rather_than_done():
    out, notes = apply_fix({}, fix(comment="Look at the gate", club_changes={
        "opening_hours": change("from 8 till late"), "phone": change(None, "1")}))
    assert out == {}
    assert len(notes) == 3 and any("Look at the gate" in n for n in notes)
    for hours in ("Mo-Fr 08:00-22:00; Sa,Su 09:00-14:00", "Mo-Su 07:00-01:00; PH off; Jan 01,Dec 25 off",
                  "Mo-Fr 08:00-14:00,16:00-24:00; Sa,Su off"):      # as the app's editor writes them
        out, notes = apply_fix({}, fix(club_changes={"opening_hours": change(hours)}))
        assert out["clubs"]["way/1"]["opening_hours"] == hours and notes == []


def test_a_report_from_icloud_is_the_data_alone():
    assert parse_fix(json.dumps(FIX, indent=2)) == FIX
    with pytest.raises(ValueError):
        parse_fix("{ broken")
