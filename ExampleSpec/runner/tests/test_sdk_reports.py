# Created by Ahmed Ragab
"""Tests for the two scripts that only look: coverage.py and compare.py."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import compare
import coverage
from devices import OWN_PLATFORM
from spec import Spec

SWIFT = [
    """
    public final class Portal { // class Fake { public func fake() {} }
      public let yield: YieldProtocol
      let hidden: Hidden
      public func sign(_ text: String = "}") async throws -> String { if a { b() } }
      public func sign(_ data: Data) {}
      @available(*, deprecated, message: "Use sign.")
      public func oldSign() {}
      func inner() {}
      private func helper() { func nested() {} }
      public static func setLogHandler() {}
    }
    """,
    "public extension Portal { func extra() {} }",
    "public protocol ReadProtocol { func discover() async }",
    "public protocol YieldProtocol: ReadProtocol { func enter<T>(_: T) }",
    "final class Hidden { public func unreachable() {} }",
]
KOTLIN = [
    """
    class Portal internal constructor(private val api: Api, val name: () -> String = { "" }) {
      /** fun fake() {} */
      val yield: Yield by lazy { Yield(api) }
      val security = Security(api)
      suspend fun <T> sign(text: String): Result<String> { return run { it } }
      @Deprecated("Use sign")
      fun oldSign() {}
      internal fun inner() {}
      companion object { fun setLogHandler() {} }
    }
    """,
    "class Security(private val api: Api) { val portal: Portal? = null\n fun scan() = 1\n private fun hidden() {} }",
    "class Yield(api: Api) : Reads { fun enter() {} }",
    "interface Reads { fun discover() }",
]


class CoverageTests(unittest.TestCase):
    def methods(self, texts, platform):
        return coverage.methods_of(coverage.read_types(texts, platform), "Portal", "portal")

    def test_finds_what_a_swift_app_can_call(self):
        self.assertEqual(self.methods(SWIFT, "ios"), {
            "portal.sign": False, "portal.oldSign": True, "portal.extra": False, "portal.yield.enter": False, "portal.yield.discover": False,
        })

    def test_finds_what_a_kotlin_app_can_call(self):
        self.assertEqual(self.methods(KOTLIN, "android"), {
            "portal.sign": False, "portal.oldSign": True, "portal.yield.enter": False, "portal.yield.discover": False, "portal.security.scan": False,
        })

    def test_says_what_has_no_use_case(self):
        methods = {"portal.a": False, "portal.b": False, "portal.c": True, "portal.api.d": False}
        text = coverage.report(methods, {"portal.a", "portal.typo", "FirebaseAuth.signIn"})
        for part in (
            "1 of 3 public", "Without a use case (1):\n  portal.b", "but deprecated (1):\n  portal.c", "not in the SDK (1):\n  portal.typo", "Not counted: 1 methods",
        ):
            self.assertIn(part, text)

    def test_every_call_in_the_catalog_exists_in_this_sdk(self):
        folder, pattern = coverage.SOURCES[OWN_PLATFORM]
        methods = coverage.all_methods([file.read_text() for file in folder.rglob(pattern)], OWN_PLATFORM)
        named = {call for call in coverage.called(Spec(), OWN_PLATFORM) if call.split(".")[0] in coverage.ROOTS}
        self.assertGreater(len(named), 100)
        self.assertEqual(sorted(named - methods.keys()), [])


class CompareTests(unittest.TestCase):
    def test_lists_a_field_that_one_platform_lacks(self):
        ios = {"r": {"items": [{"id": 1, "a": {"b": 1, "c": 2}}], "same": 1, "empty": None}, "s": {"x": 1}, "w": {"y": 1}}
        android = {"r": {"items": [{"id": 1}, {"id": 2, "z": 3}], "same": 2}, "s": {"x": 2}, "w": {"q": 1}}
        risks = {"r": {"risk": "read"}, "s": {"risk": "read"}, "w": {"risk": "testnet"}}
        self.assertEqual(sorted(compare.differences(ios, android, risks)), [("r", ["items.a"], ["items.z"]), ("s", [], [])])

    def test_the_addresses_in_a_map_are_not_fields(self):
        self.assertEqual(compare.fields({"byChain": {"eip155:1": {"n": 1}, "eip155:2": {"n": 2}}}), {"byChain", "byChain.*", "byChain.*.n"})


if __name__ == "__main__":
    unittest.main()
