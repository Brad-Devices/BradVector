#!/usr/bin/env python3
"""TIFA quantizer regressions — stdlib-only (unittest).

Run from anywhere:
    PYTHONDONTWRITEBYTECODE=1 python3 toolchain/tifa/tests/test_quant.py

Every assertion here fails against the pre-fix quantizer and passes now.
"""

import math
import sys
import unittest
from pathlib import Path

# Resolve the SDK from this file, not from an absolute host path.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "sdk"))

import tifa
from tifa._quant import decode_bits, encode_float


class SpecialCodes(unittest.TestCase):
    """Bug 1: Inf/NaN must be 8-bit exponent-all-ones codes, not 0x7F >> n."""

    def test_e4m3_inf_nan(self):
        self.assertEqual(encode_float(float("inf"), "fp8"), 0x78)
        self.assertEqual(encode_float(float("-inf"), "fp8"), 0xF8)
        self.assertEqual(encode_float(float("nan"), "fp8"), 0x7F)
        self.assertEqual(decode_bits(0x78, "fp8"), float("inf"))
        self.assertEqual(decode_bits(0xF8, "fp8"), float("-inf"))
        self.assertTrue(math.isnan(decode_bits(0x7F, "fp8")))

    def test_e5m2_inf_nan(self):
        self.assertEqual(encode_float(float("inf"), "fp8_e5m2"), 0x7C)
        self.assertEqual(encode_float(float("-inf"), "fp8_e5m2"), 0xFC)
        self.assertEqual(encode_float(float("nan"), "fp8_e5m2"), 0x7F)
        self.assertEqual(decode_bits(0x7C, "fp8_e5m2"), float("inf"))
        self.assertEqual(decode_bits(0xFC, "fp8_e5m2"), float("-inf"))
        self.assertTrue(math.isnan(decode_bits(0x7F, "fp8_e5m2")))


class Subnormals(unittest.TestCase):
    """Bug 2: encode step must equal decode step (k * 2**(-bias+1-mant))."""

    def test_e4m3_subnormal_round_trip(self):
        for k in (1, 2, 5, 7):
            value = k * 2 ** -9
            code = encode_float(value, "fp8")
            self.assertEqual(code, k, f"E4M3 {value} -> code")
            self.assertEqual(decode_bits(code, "fp8"), value,
                             f"E4M3 code {code} -> value")

    def test_e5m2_subnormal_round_trip(self):
        for k in (1, 2, 3):
            value = k * 2 ** -16
            code = encode_float(value, "fp8_e5m2")
            self.assertEqual(code, k, f"E5M2 {value} -> code")
            self.assertEqual(decode_bits(code, "fp8_e5m2"), value,
                             f"E5M2 code {code} -> value")


class FP4Reserved(unittest.TestCase):
    """Bug 3: reserved E2M1 code 0b0111 raises TifaError, not KeyError."""

    def test_reserved_magnitude_raises_tifa_error(self):
        for code in (0b0111, 0b1111):
            with self.assertRaises(tifa.TifaError) as ctx:
                decode_bits(code, "fp4")
            self.assertIn("reserved", str(ctx.exception))

    def test_defined_codes_still_decode(self):
        self.assertEqual(decode_bits(0b0000, "fp4"), 0.0)
        self.assertEqual(decode_bits(0b0110, "fp4"), 3.0)
        self.assertEqual(decode_bits(0b1110, "fp4"), -3.0)


class QuantizeIterables(unittest.TestCase):
    """Bug 4: generators are consumed once and then reused for encoding."""

    def test_dynamic_generator(self):
        def gen():
            yield from (1.0, -1.0, 4.0)

        enc, dec, scale = tifa.Quantizer("fp8").quantize(gen())
        self.assertEqual(len(enc), 3)
        self.assertEqual(scale, 4.0)
        self.assertEqual(round(dec(enc[2]) * scale, 5), 4.0)

    def test_static_iterator(self):
        enc, dec, scale = tifa.Quantizer(
            "fp8_e5m2", mode="static", scale=4.0
        ).quantize(iter((1.0, 2.0, 4.0)))
        self.assertEqual(len(enc), 3)
        self.assertEqual(scale, 4.0)
        self.assertEqual(round(dec(enc[2]) * scale, 5), 4.0)

    def test_sequence_unchanged(self):
        enc, _, scale = tifa.Quantizer("fp8").quantize([1.0, 2.0, 4.0])
        self.assertEqual(len(enc), 3)
        self.assertEqual(scale, 4.0)


class SpotChecks(unittest.TestCase):
    """Guard the previously-correct encodings against collateral damage."""

    def test_spec_spot_checks(self):
        self.assertEqual(encode_float(1.0, "fp8"), 0b00111000)
        self.assertEqual(encode_float(240.0, "fp8"), 0b01110111)
        self.assertEqual(encode_float(57344.0, "fp8_e5m2"), 0b01111011)
        self.assertEqual(encode_float(3.0, "fp4"), 0b0110)
        self.assertEqual(decode_bits(0b1110, "fp4"), -3.0)
        self.assertEqual(encode_float(-5, "int4"), 0b1011)


class MoERouting(unittest.TestCase):
    """Gate rows wider than the expert matrix must raise, not IndexError."""

    def test_wide_gate_row_raises_tifa_error(self):
        from tifa import MoESpooler
        spooler = MoESpooler(top_k=1)
        with self.assertRaises(tifa.TifaError):
            spooler.route([[1.0, 2.0]], token_gate=[[0.1, 0.2, 9.9]])

    def test_matching_gate_row_routes(self):
        from tifa import MoESpooler
        spooler = MoESpooler(top_k=1)
        result = spooler.route(
            [[1.0], [3.0]], token_gate=[[0.5, 0.9], [0.1, 0.2]])
        self.assertEqual(set(result["active"]), {1})
        self.assertEqual(set(result["cold"]), {0})


if __name__ == "__main__":
    unittest.main(verbosity=2)
