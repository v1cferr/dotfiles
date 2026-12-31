#!/usr/bin/env python3
"""The registry's tests: the computus, civil-date arithmetic, the schema rules, and the 2026
and 2027 audits against the acts as read (18/10/2026 to 31/12/2026). Run: python3 -m unittest discover -s scripts"""

import datetime as dt
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch
from types import SimpleNamespace

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import registry as r  # noqa: E402

REG = r.load(HERE.parent / "registry")
D = dt.date


def on(year, iso, **match):
    """The occurrences on a date, narrowed by field equality (applicability: one member)."""
    out = []
    for o in r.expand(REG, year):
        if o["date"] != iso:
            continue
        ok = True
        for k, v in match.items():
            if k == "applicability":
                ok &= v in o["applicability"]
            else:
                ok &= o[k] == v
        if ok:
            out.append(o)
    return out


class Computus(unittest.TestCase):
    # Western Easter Sundays from published tables.
    KNOWN = {
        2000: D(2000, 4, 23),
        2019: D(2019, 4, 21),
        2024: D(2024, 3, 31),
        2025: D(2025, 4, 20),
        2026: D(2026, 4, 5),
        2027: D(2027, 3, 28),
        2028: D(2028, 4, 16),
        2038: D(2038, 4, 25),
    }

    def test_known_easters(self):
        for y, d in self.KNOWN.items():
            self.assertEqual(r.easter(y), d, y)

    def test_carnaval_crosses_a_leap_february(self):
        # 2028 is a leap year: Easter 16/04 puts Carnaval's Tuesday on 29/02.
        days = [o["date"] for o in r.expand(REG, 2028) if o["id"].startswith("br-fed-carnaval")]
        self.assertEqual(days, ["2028-02-28", "2028-02-29"])

    def test_carnaval_2024_and_2027(self):
        self.assertEqual(r.easter(2024) - dt.timedelta(days=48), D(2024, 2, 12))
        self.assertEqual(r.easter(2027) - dt.timedelta(days=47), D(2027, 2, 9))

    def test_corpus_christi(self):
        self.assertEqual(on(2026, "2026-06-04", id="sc-corpus-christi")[0]["kind"], "religious_holiday")
        self.assertEqual(on(2028, "2028-06-15", id="sc-corpus-christi")[0]["status"], "calculated")

    def test_fixed_29_february_never_shifts(self):
        ev = {"id": "x", "rule": {"type": "fixed", "month": 2, "day": 29}}
        self.assertEqual(r.dates_of(ev, 2028), [D(2028, 2, 29)])
        self.assertEqual(r.dates_of(ev, 2027), [])

    def test_range_crosses_the_year(self):
        ev = {"id": "x", "rule": {"type": "range", "start": "2026-12-30", "end": "2027-01-02"}}
        self.assertEqual(r.dates_of(ev, 2026), [D(2026, 12, 30), D(2026, 12, 31)])
        self.assertEqual(r.dates_of(ev, 2027), [D(2027, 1, 1), D(2027, 1, 2)])


class Schema(unittest.TestCase):
    def test_registry_validates(self):
        self.assertEqual(r.validate(REG), [])

    def test_rules_reject_blurred_kinds(self):
        bad = json.loads(json.dumps(REG))
        bad["events"].append(
            {
                "id": "t-optional-general",
                "name": "x",
                "jurisdiction": "BR",
                "kind": "optional",
                "applicability": ["general"],
                "rule": {"type": "date", "date": "2026-01-02"},
                "status": "verified",
                "verified_at": "2026-10-18",
                "sources": ["br-lei-662-1949"],
            }
        )
        bad["events"].append(
            {
                "id": "t-un-holiday",
                "name": "x",
                "jurisdiction": "UN",
                "kind": "civil_holiday",
                "applicability": ["general"],
                "rule": {"type": "date", "date": "2026-01-03"},
                "status": "verified",
                "verified_at": "2099-01-01",
                "sources": ["un-observances"],
            }
        )
        errs = " | ".join(r.validate(bad, today=D(2026, 10, 18)))
        self.assertIn("never applies to the general population", errs)
        self.assertIn("never a Brazilian holiday", errs)
        self.assertIn("verified_at in the future", errs)


class Audit2026(unittest.TestCase):
    """Portaria 2083/2025 (São Carlos), item by item, with what Portarias 409 and 1405/2026 reworded:
    (date, kind, jurisdiction, applicability). Portaria 1570/2026 has a test of its own."""

    PORTARIA_2083 = [
        ("2026-02-16", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-02-17", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-02-18", "optional_partial", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-04-02", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-04-03", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2026-04-20", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-04-21", "civil_holiday", "BR", "general"),
        ("2026-05-01", "civil_holiday", "BR", "general"),
        ("2026-06-04", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2026-06-05", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-07-09", "civil_holiday", "BR-SP", "general"),
        ("2026-07-10", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-08-15", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2026-09-07", "civil_holiday", "BR", "general"),
        ("2026-10-12", "civil_holiday", "BR", "general"),
        ("2026-10-15", "civil_holiday", "BR-SP-SAO-CARLOS", "municipal_education"),
        ("2026-10-26", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-11-02", "civil_holiday", "BR", "general"),
        ("2026-11-03", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-11-04", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2026-11-15", "civil_holiday", "BR", "general"),
        ("2026-11-20", "civil_holiday", "BR", "general"),
        ("2026-12-24", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2026-12-25", "civil_holiday", "BR", "general"),
        ("2026-12-31", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
    ]

    def test_every_item_of_portaria_2083(self):
        for iso, kind, jur, appl in self.PORTARIA_2083:
            hits = on(2026, iso, kind=kind, jurisdiction=jur, applicability=appl)
            self.assertEqual(len(hits), 1, f"{iso} {kind} {jur} {appl}")
            self.assertEqual(hits[0]["status"], "verified", iso)

    def test_item_xxv_new_year_2027(self):
        self.assertEqual(len(on(2027, "2027-01-01", id="br-confraternizacao")), 1)

    def test_partial_hours_differ_by_act(self):
        self.assertEqual(on(2026, "2026-02-18", id="sc-mun-cinzas")[0]["partial"], {"until": "12:00"})
        self.assertEqual(on(2026, "2026-02-18", id="br-fed-cinzas")[0]["partial"], {"until": "14:00"})
        self.assertEqual(on(2026, "2026-12-24", id="br-fed-vespera-natal-2026")[0]["partial"], {"after": "13:00"})

    # The dated municipal days and their item in Portaria 2083/2025 as it stands after its amendments:
    # Portaria 409/2026 inserted item IV, so everything after Cinzas moved down.
    CURRENT_ITEMS = {
        "2026-04-02": "IV",
        "2026-04-20": "VI",
        "2026-06-05": "X",
        "2026-07-10": "XII",
        "2026-10-15": "XVI",
        "2026-10-26": "XVII",
        "2026-11-03": "XIX",
        "2026-12-23": "XXIII",
        "2026-12-24": "XXIV",
        "2026-12-28": "XXVI",
        "2026-12-29": "XXVII",
        "2026-12-30": "XXVIII",
        "2026-12-31": "XXIX",
    }

    def test_dated_municipal_days_cite_their_current_item(self):
        dated = {
            e["rule"]["date"]: e["basis"]
            for e in REG["events"]
            if e["rule"]["type"] == "date"
            and e["rule"]["date"].startswith("2026")
            and {"municipal_admin", "municipal_education"} & set(e["applicability"])
        }
        self.assertEqual(sorted(dated), sorted(self.CURRENT_ITEMS))
        for iso, item in self.CURRENT_ITEMS.items():
            self.assertRegex(dated[iso], rf"\b{item}\b", iso)

    def test_28_october_is_a_working_day_after_portaria_1405(self):
        self.assertEqual([o["id"] for o in on(2026, "2026-10-28") if o["kind"] != "observance"], [])
        self.assertIn(
            "sc-portaria-1405-2026", on(2026, "2026-10-26", id="sc-mun-funcionario-publico-2026")[0]["sources"]
        )

    def test_december_as_reworded_by_portaria_1570(self):
        days = [
            o
            for o in r.expand(REG, 2026)
            if o["date"].startswith("2026-12") and "municipal_admin" in o["applicability"]
        ]
        self.assertEqual([o["date"][-2:] for o in days], ["23", "24", "28", "29", "30", "31"])
        for o in days:
            self.assertEqual((o["kind"], o["status"]), ("optional", "verified"), o["date"])
            self.assertNotIn("partial", o)
            self.assertIn("sc-portaria-1570-2026", o["sources"])

    def test_federal_servant_day_moved_by_portaria_mgi_8821(self):
        self.assertEqual(on(2026, "2026-10-28", applicability="federal_admin"), [])
        o = on(2026, "2026-10-30", id="br-fed-servidor-2026")[0]
        self.assertEqual((o["kind"], o["status"]), ("optional", "verified"))
        self.assertIn("br-portaria-mgi-8821-2026", o["sources"])

    def test_good_friday_keeps_both_sources(self):
        o = on(2026, "2026-04-03", id="sc-paixao-de-cristo")[0]
        self.assertIn("br-portaria-mgi-11460-2025", o["sources"])
        self.assertIn("sc-portaria-2083-2025", o["sources"])

    def test_corpus_christi_two_records_one_day(self):
        kinds = sorted(o["kind"] for o in on(2026, "2026-06-04") if "Corpus" in o["name"])
        self.assertEqual(kinds, ["optional", "religious_holiday"])

    def test_teachers_day_is_restricted(self):
        o = on(2026, "2026-10-15", id="sc-dia-do-professor-2026")[0]
        self.assertEqual(o["applicability"], ["municipal_education"])

    def test_14_general_holidays_in_sao_carlos(self):
        # The count the city publishes: the general holidays that hold in São Carlos in 2026.
        n = [o for o in r.expand(REG, 2026) if o["kind"] in r.HOLIDAY_KINDS and "general" in o["applicability"]]
        self.assertEqual(len(n), 14, [o["id"] for o in n])


class Audit2027(unittest.TestCase):
    """The 2027 acts, item by item: (date, kind, jurisdiction, applicability)."""

    # Portaria 1576/2026 (São Carlos), items I to XXIV.
    PORTARIA_1576 = [
        ("2027-02-08", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-02-09", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-02-10", "optional_partial", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-03-26", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2027-04-21", "civil_holiday", "BR", "general"),
        ("2027-05-01", "civil_holiday", "BR", "general"),
        ("2027-05-27", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2027-05-28", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-07-09", "civil_holiday", "BR-SP", "general"),
        ("2027-08-15", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2027-09-06", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-09-07", "civil_holiday", "BR", "general"),
        ("2027-10-11", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-10-12", "civil_holiday", "BR", "general"),
        ("2027-10-15", "civil_holiday", "BR-SP-SAO-CARLOS", "municipal_education"),
        ("2027-11-02", "civil_holiday", "BR", "general"),
        ("2027-11-03", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-11-04", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2027-11-05", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-11-15", "civil_holiday", "BR", "general"),
        ("2027-11-20", "civil_holiday", "BR", "general"),
        ("2027-12-24", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
        ("2027-12-25", "civil_holiday", "BR", "general"),
        ("2027-12-31", "optional", "BR-SP-SAO-CARLOS", "municipal_admin"),
    ]

    # Decreto SP 71.128/2026, art. 1º: items I to X and the 29/10 of its sole paragraph.
    DECRETO_71128 = [
        "2027-02-08",
        "2027-02-09",
        "2027-02-10",
        "2027-05-27",
        "2027-05-28",
        "2027-09-06",
        "2027-10-11",
        "2027-10-29",
        "2027-11-01",
        "2027-12-24",
        "2027-12-31",
    ]

    # Portaria MGI 10.334/2026, art. 1º, items I and IV to XX. Items II and III (4 and 5 January) hold
    # only for federal units in Brasília, so they have no record: a test of their own below.
    PORTARIA_MGI_10334 = [
        ("2027-01-01", "civil_holiday", "BR", "general"),
        ("2027-02-08", "optional", "BR", "federal_admin"),
        ("2027-02-09", "optional", "BR", "federal_admin"),
        ("2027-02-10", "optional_partial", "BR", "federal_admin"),
        ("2027-03-26", "religious_holiday", "BR-SP-SAO-CARLOS", "general"),
        ("2027-04-21", "civil_holiday", "BR", "general"),
        ("2027-05-01", "civil_holiday", "BR", "general"),
        ("2027-05-27", "optional", "BR", "federal_admin"),
        ("2027-05-28", "optional", "BR", "federal_admin"),
        ("2027-09-07", "civil_holiday", "BR", "general"),
        ("2027-10-12", "civil_holiday", "BR", "general"),
        ("2027-11-01", "optional", "BR", "federal_admin"),
        ("2027-11-02", "civil_holiday", "BR", "general"),
        ("2027-11-15", "civil_holiday", "BR", "general"),
        ("2027-11-20", "civil_holiday", "BR", "general"),
        ("2027-12-24", "optional_partial", "BR", "federal_admin"),
        ("2027-12-25", "civil_holiday", "BR", "general"),
        ("2027-12-31", "optional_partial", "BR", "federal_admin"),
    ]

    def optional_days(self, applicability):
        """The dates an act of that administration declared optional: verified, so no pending one."""
        return [
            o["date"]
            for o in r.expand(REG, 2027)
            if applicability in o["applicability"] and o["kind"].startswith("optional") and o["status"] == "verified"
        ]

    def test_every_item_of_portaria_1576(self):
        for iso, kind, jur, appl in self.PORTARIA_1576:
            hits = on(2027, iso, kind=kind, jurisdiction=jur, applicability=appl)
            self.assertEqual(len(hits), 1, f"{iso} {kind} {jur} {appl}")
            self.assertEqual(hits[0]["status"], "verified", iso)

    def test_item_xxv_new_year_2028(self):
        self.assertEqual(len(on(2028, "2028-01-01", id="br-confraternizacao")), 1)

    def test_no_municipal_optional_day_beyond_the_act(self):
        listed = [iso for iso, kind, _, _ in self.PORTARIA_1576 if kind.startswith("optional")]
        self.assertEqual(self.optional_days("municipal_admin"), listed)

    def test_every_item_of_decreto_71128_and_no_other(self):
        self.assertEqual(self.optional_days("state_admin"), self.DECRETO_71128)
        for iso in self.DECRETO_71128:
            self.assertEqual(len(on(2027, iso, jurisdiction="BR-SP", applicability="state_admin")), 1, iso)

    def test_every_item_of_portaria_mgi_10334_and_no_other(self):
        for iso, kind, jur, appl in self.PORTARIA_MGI_10334:
            hits = on(2027, iso, kind=kind, jurisdiction=jur, applicability=appl)
            self.assertEqual(len(hits), 1, f"{iso} {kind} {jur} {appl}")
            self.assertEqual(hits[0]["status"], "verified", iso)
            if appl == "federal_admin":
                self.assertIn("br-portaria-mgi-10334-2026", hits[0]["sources"], iso)
        listed = [iso for iso, kind, _, _ in self.PORTARIA_MGI_10334 if kind.startswith("optional")]
        self.assertEqual(self.optional_days("federal_admin"), listed)

    def test_federal_hours(self):
        hours = {o["date"]: o["partial"] for o in r.expand(REG, 2027) if "federal_admin" in o["applicability"] and "partial" in o}
        self.assertEqual(
            hours,
            {"2027-02-10": {"until": "14:00"}, "2027-12-24": {"after": "13:00"}, "2027-12-31": {"after": "13:00"}},
        )

    def test_federal_servant_day_is_observed_on_1_november(self):
        self.assertEqual(on(2027, "2027-10-28", applicability="federal_admin"), [])
        self.assertEqual(on(2027, "2027-11-01", applicability="federal_admin")[0]["id"], "br-fed-servidor-2027")

    def test_inauguration_days_of_brasilia_are_not_recorded(self):
        for iso in ("2027-01-04", "2027-01-05"):
            self.assertEqual([o["id"] for o in on(2027, iso) if o["kind"] != "observance"], [], iso)

    def test_state_cinzas_hours(self):
        self.assertEqual(on(2027, "2027-02-10", id="sp-adm-cinzas")[0]["partial"], {"until": "12:00"})

    def test_state_days_start_with_the_first_act_read(self):
        self.assertEqual([o for o in r.expand(REG, 2026) if "state_admin" in o["applicability"]], [])
        self.assertEqual(on(2028, "2028-02-29", id="sp-adm-carnaval-terca")[0]["status"], "pending")

    def test_municipal_cinzas_hours(self):
        self.assertEqual(on(2027, "2027-02-10", id="sc-mun-cinzas")[0]["partial"], {"until": "12:00"})

    def test_easter_holidays_carry_the_year_act(self):
        for iso, i in (("2027-03-26", "sc-paixao-de-cristo"), ("2027-05-27", "sc-corpus-christi")):
            self.assertIn("sc-portaria-1576-2026", on(2027, iso, id=i)[0]["sources"])
        self.assertIn("br-portaria-mgi-10334-2026", on(2027, "2027-03-26", id="sc-paixao-de-cristo")[0]["sources"])

    def test_14_general_holidays_in_sao_carlos(self):
        n = [o for o in r.expand(REG, 2027) if o["kind"] in r.HOLIDAY_KINDS and "general" in o["applicability"]]
        self.assertEqual(len(n), 14, [o["id"] for o in n])


    def test_un_list_read_for_2027(self):
        """The UN page as read on 29/12/2026: 248 rows, less one repeated and one with no 2027 date."""
        days = [o for o in r.expand(REG, 2027) if o["jurisdiction"] == "UN"]
        self.assertEqual({(o["kind"], o["status"], o["verified_at"]) for o in days}, {("observance", "verified", "2026-12-29")})
        self.assertEqual(len(days), 246)
        # A/RES/80/302: observed annually beginning in 2027.
        self.assertEqual(len([o for o in days if o["date"] == "2027-08-31" and "Artificial Intelligence" in o["name"]]), 1)
        self.assertEqual([o for o in days if "Science and Peace" in o["name"]], [])


class FutureYears(unittest.TestCase):
    def test_no_optional_day_is_assumed(self):
        o = on(2028, "2028-02-28", id="br-fed-carnaval-segunda")[0]
        self.assertEqual(o["status"], "pending")
        self.assertEqual([x for x in r.expand(REG, 2027) if x["id"] == "sc-mun-2026-07-10"], [])

    def test_consciencia_negra_from_2024(self):
        self.assertEqual(on(2023, "2023-11-20", id="br-consciencia-negra"), [])
        self.assertEqual(len(on(2024, "2024-11-20", id="br-consciencia-negra")), 1)

    def test_year_turn(self):
        last = [o["date"] for o in r.expand(REG, 2026)][-1]
        first = [o["date"] for o in r.expand(REG, 2027)][0]
        self.assertTrue(last.startswith("2026-12") and first.startswith("2027-01"))

    def test_observances_only_for_the_year_read(self):
        for year, read in ((2025, False), (2026, True), (2027, True), (2028, False)):
            self.assertEqual(any(o["jurisdiction"] == "UN" for o in r.expand(REG, year)), read, year)


class ImportUn(unittest.TestCase):
    """The UN page's rows: a linked and an unlinked title, a fixed day, and the movable ones."""

    @staticmethod
    def row(title, iso, doc=""):
        d = D.fromisoformat(iso)
        link = f' (<a href="https://docs.un.org/{doc}">{doc}</a>)' if doc else ""
        return (
            '<div class="views-row views-row-1">\n'
            f'<span class="views-field views-field-title">  <span class="field-content">{title}</span>  </span>\n'
            f'<span class="views-field views-field-field-url">  <span class="field-content">{link}</span>  </span>\n'
            '<div class="views-field views-field-field-event-date-1"><div class="field-content"><span property="dc:date" '
            f'content="{iso}T00:00:00+00:00" class="date-display-single">{d:%d %b}</span></div></div></div>\n'
        )

    def run_import(self, year, *rows):
        out, warnings = r.import_un("".join(rows), year, "2026-12-24", r.load_movable(HERE.parent / "registry"))
        return {(e["name"], e["rule"]["date"]): e for e in out["events"]}, out["sources"], "\n".join(warnings)

    def test_name_comes_from_the_title_linked_or_not(self):
        got, sources, warnings = self.run_import(
            2026,
            self.row('<a href="/en/observances/wellness">International Wellness Day</a>', "2026-04-15", "A/RES/80/249"),
            self.row("International Day of Greening the Planet", "2026-04-22", "A/RES/80/300"),
            self.row("A Day Without a Document", "2026-04-23"),
        )
        self.assertEqual(
            sorted(got),
            [
                ("A Day Without a Document", "2026-04-23"),
                ("International Day of Greening the Planet", "2026-04-22"),
                ("International Wellness Day", "2026-04-15"),
            ],
        )
        greening = got["International Day of Greening the Planet", "2026-04-22"]
        self.assertEqual(greening["sources"], ["un-observances", "un-doc-a-res-80-300"])
        self.assertEqual(sources["un-doc-a-res-80-300"]["url"], "https://docs.un.org/A/RES/80/300")
        self.assertEqual(warnings, "")

    def test_movable_day_follows_its_rule_not_the_page(self):
        rows = [
            self.row("International Day of Cooperatives ", "2025-07-05", "A/RES/47/90"),
            self.row("World Habitat Day", "2025-10-06"),
            self.row("World Philosophy Day [UNESCO]", "2024-11-21"),
        ]
        got, sources, warnings = self.run_import(2026, *rows)
        self.assertEqual(sorted(x[1] for x in got), ["2026-07-04", "2026-10-05", "2026-11-19"])
        coop = got["International Day of Cooperatives", "2026-07-04"]
        self.assertEqual(coop["sources"], ["un-observances", "un-doc-a-res-47-90", "un-rule-cooperatives"])
        self.assertIn("un-rule-cooperatives", sources)
        self.assertIn("2025-07-05", warnings)
        got, _, _ = self.run_import(2027, *rows)
        self.assertEqual(sorted(x[1] for x in got), ["2027-07-03", "2027-10-04", "2027-11-18"])

    def test_day_twice_a_year_keeps_one_record_a_month(self):
        name = "World Migratory Bird Day [UNEP]"
        got, _, _ = self.run_import(2026, *(self.row(name, d) for d in ("2026-05-09", "2026-10-09", "2026-10-09")))
        self.assertEqual(sorted(got), [(name, "2026-05-09"), (name, "2026-10-10")])

    def test_movable_day_with_no_known_date_is_left_out(self):
        name = "International Week of Science and Peace, 9-15 November"
        row = self.row(name, "2021-11-09")
        self.assertEqual(list(self.run_import(2026, row)[0]), [(name, "2026-11-09")])
        got, _, warnings = self.run_import(2027, row)
        self.assertEqual(got, {})
        self.assertIn(f"LEFT OUT: {name}", warnings)

    def test_day_is_left_out_before_its_first_year(self):
        # A/RES/80/302, paragraph 1: "to be observed annually beginning in 2027".
        name = "International Day of Safe, Secure and Trustworthy Artificial Intelligence"
        row = self.row(name, "2026-08-31", "A/RES/80/302")
        got, sources, warnings = self.run_import(2026, row)
        self.assertEqual((got, sources), ({}, {}))
        self.assertIn(f"not observed yet: {name} begins in 2027", warnings)
        for year in (2027, 2028):
            self.assertEqual(list(self.run_import(year, row)[0]), [(name, f"{year}-08-31")])

    def test_last_weekday_of_a_month(self):
        # IMO: the final Thursday of September; 24/09/2026 and 25/09/2025 are its own published dates.
        row = self.row("World Maritime Day", "2025-09-24")
        for year, iso in ((2025, "2025-09-25"), (2026, "2026-09-24"), (2027, "2027-09-30")):
            self.assertEqual(list(self.run_import(year, row)[0]), [("World Maritime Day", iso)])

    def test_another_years_date_is_never_stamped_in_silence(self):
        got, _, warnings = self.run_import(2026, self.row("World Braille Day", "2021-01-04"))
        self.assertEqual(list(got), [("World Braille Day", "2026-01-04")])
        self.assertIn("2021-01-04 World Braille Day", warnings)

    def test_unreadable_row_is_reported(self):
        got, _, warnings = self.run_import(2026, '<div class="views-row views-row-1">a new shape</div>')
        self.assertEqual(got, {})
        self.assertIn("unreadable row", warnings)

    def test_registry_records_agree(self):
        """The committed records carry names, and each movable day its computed or confirmed date."""
        movable = r.load_movable(HERE.parent / "registry")
        events = [e for e in REG["events"] if e["jurisdiction"] == "UN"]
        self.assertEqual([e["name"] for e in events if e["name"][:2] == "A/" or " C/" in e["name"]], [])
        for year in (2026, 2027):
            for name in movable["days"]:
                with self.subTest(name, year=year):
                    want = r.movable_dates(movable["days"][name], year)
                    dates = [D.fromisoformat(e["rule"]["date"]) for e in events if e["name"] == name]
                    self.assertEqual([d for d in dates if d.year == year], want)
        for name, first in movable["first_year"].items():
            with self.subTest(name):
                years = [D.fromisoformat(e["rule"]["date"]).year for e in events if e["name"] == name]
                self.assertEqual(min(years), first["year"])


class Build(unittest.TestCase):
    def test_build_is_json_and_ordered(self):
        b = r.build(REG, 2025, 2027)
        self.assertEqual(sorted(b["years"]), ["2025", "2026", "2027"])
        dates = [o["date"] for o in b["years"]["2026"]]
        self.assertEqual(dates, sorted(dates))
        json.dumps(b)


class SourceWatch(unittest.TestCase):
    def test_new_source_needs_review(self):
        reg = {"sources": {"new": {"url": "https://example.org/official", "watch": True}}}
        with patch.object(r, "fetch", return_value=b"<p>Official dates</p>"):
            lock, report = r.check_sources(reg, {}, "2026-10-18")
        self.assertEqual(report[0]["state"], "new")
        self.assertIn("new", lock)
        self.assertTrue(r.review_needed(report))

    def test_unchanged_source_is_quiet(self):
        body = b"<p>Official dates</p>"
        reg = {"sources": {"official": {"url": "https://example.org/official", "watch": True}}}
        prev = {"official": {"fingerprint": r.fingerprint(body), "seen_at": "2026-10-17"}}
        with patch.object(r, "fetch", return_value=body):
            lock, report = r.check_sources(reg, prev, "2026-10-18")
        self.assertEqual(report[0]["state"], "unchanged")
        self.assertEqual(lock["official"]["seen_at"], "2026-10-17")
        self.assertFalse(r.review_needed(report))

    def test_unreachable_keeps_previous_baseline(self):
        reg = {"sources": {"official": {"url": "https://example.org/official", "watch": True}}}
        prev = {"official": {"fingerprint": "sha256:baseline", "seen_at": "2026-10-17"}}
        with patch.object(r, "fetch", side_effect=RuntimeError("timeout")):
            lock, report = r.check_sources(reg, prev, "2026-10-18")
        self.assertEqual(report[0]["state"], "unreachable")
        self.assertEqual(lock, prev)
        self.assertTrue(r.review_needed(report))

    def test_aia_certificate_must_validate_before_curl_retry(self):
        """Reject an untrusted AIA issuer without ever retrying using --cacert."""
        calls = []
        leaf = b"-----BEGIN CERTIFICATE-----\\nleaf\\n-----END CERTIFICATE-----"
        issuer = b"-----BEGIN CERTIFICATE-----\\nissuer\\n-----END CERTIFICATE-----"

        def fake_run(command, *args, **kwargs):
            calls.append(command)
            if command[0] == "curl" and "--cacert" not in command:
                if "http://issuer.example/ca.der" in command:
                    return SimpleNamespace(returncode=0, stdout=b"DER", stderr=b"")
                return SimpleNamespace(returncode=60, stdout=b"", stderr=b"untrusted issuer")
            if command[:2] == ["openssl", "s_client"]:
                return SimpleNamespace(returncode=0, stdout=leaf, stderr=b"")
            if command[:3] == ["openssl", "x509", "-noout"]:
                return SimpleNamespace(returncode=0, stdout=b"CA Issuers - URI:http://issuer.example/ca.der", stderr=b"")
            if command[:3] == ["openssl", "x509", "-inform"]:
                return SimpleNamespace(returncode=0, stdout=issuer, stderr=b"")
            if command[:2] == ["openssl", "verify"]:
                self.assertIn("-verify_hostname", command)
                self.assertIn("-untrusted", command)
                self.assertIn("-CAfile", command)
                return SimpleNamespace(returncode=2, stdout=b"", stderr=b"untrusted issuer")
            raise AssertionError(f"Unexpected command: {command!r}")

        # The Nix build sandbox has no /etc/ssl/certs/ca-certificates.crt.
        # The trust-anchor path is a fixture; the OpenSSL failure is what this test exercises.
        with (
            patch.object(r.subprocess, "run", side_effect=fake_run),
            patch.object(r.Path, "exists", return_value=True),
        ):
            with self.assertRaisesRegex(RuntimeError, "could not be verified"):
                r.fetch("https://example.org/official")
        self.assertTrue(any(c[:2] == ["openssl", "verify"] for c in calls))
        self.assertFalse(any("--cacert" in c for c in calls))

    def test_review_needed_changed_source(self):
        self.assertTrue(r.review_needed([{"state": "changed"}]))
        self.assertFalse(r.review_needed([{"state": "unchanged"}]))


if __name__ == "__main__":
    unittest.main()
