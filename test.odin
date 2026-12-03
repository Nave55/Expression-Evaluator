package eval

import "core:math"
import "core:testing"

EPSILON :: 1e-9

@(test)
test_valid_arithmetic_and_precedence :: proc(t: ^testing.T) {
	cases := []struct {
		expr: string,
		want: f64,
	} {
		{"42", 42},
		{"4.0", 4.0},
		{"4.4", 4.4},
		{"-5", -5},
		{"+5", 5},
		{"--5", 5},
		{"-(3 + 2)", -5},
		{"2 + 3 * 4", 14},
		{"(2 + 3) * 4", 20},
		{"20 - 6 - 3", 11},
		{"24 / 6 / 2", 2},
		{"5 / 2", 2.5},
		{"10 % 3", 1},
		{"-10 % 3", -1},
		{"-10 %% 3", 2}, // Euclidean/floored remainder in Odin
		{"// leading comment\n1 + 2 // inline comment\n* 3", 7},
	}

	for c in cases {
		got, ok := eval_expr(c.expr)
		testing.expectf(t, ok, "expected %q to succeed", c.expr)
		testing.expectf(
			t,
			math.abs(got - c.want) <= EPSILON,
			"for %q: got %v, want %v",
			c.expr,
			got,
			c.want,
		)
	}
}

@(test)
test_valid_bitwise_and_shifts :: proc(t: ^testing.T) {
	cases := []struct {
		expr: string,
		want: f64,
	} {
		{"(4 << 2) + (20 >> 1)", 26},
		{"6 & 3", 2},
		{"6 | 3", 7},
		{"6 ~ 3", 5},
		{"1 | 2 & 4", 1}, // AND has higher precedence than OR
		{"(1 | 2) & 4", 0},
		{"1 << 1 + 1", 4}, // TERM (+) has higher precedence than SHIFT (<<)
		{"(1 << 1) + 1", 3},
		{"1 << 0", 1},
		{"1 >> 0", 1},
		{"1 << --1", 2},
		{"1 << (3 - 1)", 4},
		{"1 << 63", f64(u64(1) << 63)},
	}

	for c in cases {
		got, ok := eval_expr(c.expr)
		testing.expectf(t, ok, "expected %q to succeed", c.expr)
		testing.expectf(
			t,
			math.abs(got - c.want) <= EPSILON,
			"for %q: got %v, want %v",
			c.expr,
			got,
			c.want,
		)
	}
}

@(test)
test_parse_failures :: proc(t: ^testing.T) {
	invalid_exprs := []string {
		"",
		"   ",
		"// only a comment",
		"+",
		"-",
		"1 +",
		"(2 + 3) << 1-",
		"* 2",
		"/ 2",
		"& 2",
		"1 + * 2",
		"(2 + 3) << 1()",
		"(1 + 2",
		"1 + 2)",
		"()",
		"1 2",
		"(1 + 2) (3 + 4)",
		"@",
		"$",
		"1 < 2",
		"1 > 2",
		"4.0 & 2",
		"4 & 4.0",
		"1.5 | 2",
		"2 | 1.5",
		"1.5 & 2",
		"2 & 1.5",
		"1.5 ~ 2",
		"2 ~ 1.5",
		"1.5 << 2",
		"2 << 1.5",
		"1.5 >> 2",
		"2 >> 1.5",
		"1.5 % 2",
		"2 % 1.5",
		"1.5 %% 2",
		"2 %% 1.5",
		"1 / 0",
		"1 / (2 - 2)",
		"5 % 0",
		"5 % (3 - 3)",
		"5 %% 0",
		"5 %% (3 - 3)",
		"1 << -1",
		"1 >> -1",
		"1 >> -2",
		"1 << (2 - 3)",
		"1 >> (2 - 3)",
		"1 << 64",
		"1 >> 64",
		"1 >> 65",
		"1 << (60 + 4)",
		"1 >> (60 + 4)",
	}

	for expr in invalid_exprs {
		parser := Parser{}
		init_parser(&parser, expr)
		_, ok := parse_expression(&parser)
		testing.expectf(t, !ok, "expected %q to fail parsing", expr)
		testing.expectf(t, parser.had_error, "expected %q to set parser.had_error", expr)
		testing.expectf(t, parser.error != "", "expected %q to produce an error message", expr)
	}
}
