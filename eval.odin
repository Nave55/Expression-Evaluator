package eval

import "core:fmt"
import "core:strconv"

// odinfmt: disable
TokenType :: enum u8 {
	PLUS,              // '+'
	MINUS,             // '-'
	SLASH,             // '/'
	STAR,              // '*'
	PERCENT,           // '%'
	PERCENT_PERCENT,   // '%%'
	LEFT_PAREN,        // '('
	RIGHT_PAREN,       // ')'
	DOT,               // '.'
	AND,               // '&'
	OR,                // '|'
	XOR,               // '~'
	SHIFT_LEFT,        // '<<'
	SHIFT_RIGHT,       // '>>'
	WHOLE_NUMBER,      // '42', '4.0'
	FRACTIONAL_NUMBER, // '4.4', '2.2'
	ERROR,
	END,
}
// odinfmt: enable

Token :: struct {
	type:   TokenType,
	lexeme: string,
	start:  int,
}

Scanner :: struct {
	source:  string,
	start:   int,
	current: int,
}

_make_token :: proc(scanner: ^Scanner, type: TokenType) -> Token {
	return Token {
		type = type,
		lexeme = string(scanner.source[scanner.start:scanner.current]),
		start = scanner.start,
	}
}

_error_token :: proc(scanner: Scanner, message: string) -> Token {
	return Token{type = .ERROR, lexeme = message, start = scanner.start}
}

_init_scanner :: proc(scanner: ^Scanner, source: string) {
	scanner.source = source
}

_format_error :: proc(scanner: Scanner, r: rune, msg: string) -> string {
	pos := clamp(scanner.start, 0, max(0, len(scanner.source) - 1))

	pad_buf: [256]byte
	pad_len := min(pos + 1, len(pad_buf))
	for i in 0 ..< pad_len {
		pad_buf[i] = ' '
	}

	return fmt.tprintf("%s '%c':\n'%s'\n%s^", msg, r, scanner.source, string(pad_buf[:pad_len]))
}

_format_token_error :: proc(scanner: Scanner, tok: Token, msg: string) -> string {
	pos := clamp(tok.start, 0, max(0, len(scanner.source) - 1))

	pad_buf: [256]byte
	pad_len := min(pos + 1, len(pad_buf))
	for i in 0 ..< pad_len {
		pad_buf[i] = ' '
	}

	return fmt.tprintf(
		"%s '%s':\n'%s'\n%s^",
		msg,
		tok.lexeme,
		scanner.source,
		string(pad_buf[:pad_len]),
	)
}

_is_digit :: proc(c: rune) -> bool {
	return c >= '0' && c <= '9'
}

_is_at_end :: proc(scanner: Scanner, off: int = 0) -> bool {
	return scanner.current + off >= len(scanner.source)
}

_advance :: proc(scanner: ^Scanner) -> rune {
	r := scanner.source[scanner.current]
	scanner.current += 1
	return rune(r)
}

_peek :: proc(scanner: Scanner) -> rune {
	if _is_at_end(scanner) { return -1 }
	return rune(scanner.source[scanner.current])
}

_peek_next :: proc(scanner: Scanner) -> rune {
	if _is_at_end(scanner, 1) { return -1 }
	return rune(scanner.source[scanner.current + 1])
}

_match :: proc(scanner: ^Scanner, expected: rune) -> (ok: bool) {
	(!_is_at_end(scanner^)) or_return
	(rune(scanner.source[scanner.current]) == expected) or_return
	scanner.current += 1
	return true
}

_skip_whitespace :: proc(scanner: ^Scanner) {
	for {
		r := _peek(scanner^)

		switch r {
		case ' ', '\r', '\t', '\n': _advance(scanner)
		case '/': if _peek_next(scanner^) == '/' {
					for _peek(scanner^) != '\n' && !_is_at_end(scanner^) {
						_advance(scanner)
					}
				} else {
					return
				}
		case: return
		}
	}
}

_number :: proc(scanner: ^Scanner) -> Token {
	for _is_digit(_peek(scanner^)) {
		_advance(scanner)
	}

	is_fractional := false
	if _peek(scanner^) == '.' && _is_digit(_peek_next(scanner^)) {
		_advance(scanner)
		for _is_digit(_peek(scanner^)) {
			if _advance(scanner) != '0' {
				is_fractional = true
			}
		}
	}

	return _make_token(scanner, is_fractional ? .FRACTIONAL_NUMBER : .WHOLE_NUMBER)
}

_scan_token :: proc(scanner: ^Scanner) -> Token {
	_skip_whitespace(scanner)
	scanner.start = scanner.current

	if _is_at_end(scanner^) { return _make_token(scanner, .END) }
	r := _advance(scanner)
	if _is_digit(r) { return _number(scanner) }

	switch r {
	case '(': return _make_token(scanner, .LEFT_PAREN)
	case ')': return _make_token(scanner, .RIGHT_PAREN)
	case '.': return _make_token(scanner, .DOT)
	case '+': return _make_token(scanner, .PLUS)
	case '-': return _make_token(scanner, .MINUS)
	case '*': return _make_token(scanner, .STAR)
	case '/': return _make_token(scanner, .SLASH)
	case '&': return _make_token(scanner, .AND)
	case '|': return _make_token(scanner, .OR)
	case '~': return _make_token(scanner, .XOR)
	case '%': return _make_token(scanner, _match(scanner, '%') ? .PERCENT_PERCENT : .PERCENT)
	case '<':
		if _match(scanner, '<') { return _make_token(scanner, .SHIFT_LEFT) }
		return _error_token(scanner^, _format_error(scanner^, r, "Unexpected token"))
	case '>':
		if _match(scanner, '>') { return _make_token(scanner, .SHIFT_RIGHT) }
		return _error_token(scanner^, _format_error(scanner^, r, "Unexpected token"))
	}

	return _error_token(scanner^, _format_error(scanner^, r, "Unexpected token"))
}

Precedence :: enum u8 {
	NONE = 0,
	OR,
	XOR,
	AND,
	SHIFT,
	TERM,
	FACTOR,
	UNARY,
	PRIMARY,
}

Parsed_Expr :: struct {
	tok:           Token,
	val:           f64,
	is_fractional: bool,
	is_negative:   bool,
}

Parser :: struct {
	scanner:   Scanner,
	current:   Token,
	previous:  Token,
	error:     string,
	had_error: bool,
}

init_parser :: proc(p: ^Parser, source: string) {
	_init_scanner(&p.scanner, source)
	_advance_parser(p)
}

_format_end_error :: proc(scanner: Scanner, msg: string) -> string {
	pad_buf: [256]byte
	pad_len := min(len(scanner.source) + 1, len(pad_buf))
	for i in 0 ..< pad_len {
		pad_buf[i] = ' '
	}

	return fmt.tprintf(
		"%s at end of input:\n'%s'\n%s^",
		msg,
		scanner.source,
		string(pad_buf[:pad_len]),
	)
}

_parser_error :: proc(p: ^Parser, tok: Token, msg: string) {
	if p.had_error { return }

	s := p.scanner

	if tok.type == .END || tok.start >= len(s.source) {
		p.error = _format_end_error(s, msg)
		p.had_error = true
		return
	}

	s.start = tok.start
	r := rune(s.source[tok.start])

	p.error = _format_error(s, r, msg)
	p.had_error = true
}

_advance_parser :: proc(p: ^Parser) {
	if p.had_error { return }

	p.previous = p.current
	p.current = _scan_token(&p.scanner)
	if p.current.type == .ERROR {
		p.error = p.current.lexeme
		p.had_error = true
	}
}

_consume :: proc(p: ^Parser, expected: TokenType, msg: string) -> bool {
	if p.had_error { return false }

	if p.current.type == expected {
		_advance_parser(p)
		return true
	}

	_parser_error(p, p.current, msg)
	return false
}

_infix_precedence :: proc(t: TokenType) -> Precedence {
	#partial switch t {
	case .OR: return .OR
	case .XOR: return .XOR
	case .AND: return .AND
	case .SHIFT_LEFT, .SHIFT_RIGHT: return .SHIFT
	case .PLUS, .MINUS: return .TERM
	case .STAR, .SLASH, .PERCENT, .PERCENT_PERCENT: return .FACTOR
	case: return .NONE
	}
}

_requires_whole :: proc(op: TokenType) -> bool {
	#partial switch op {
	case .OR, .XOR, .AND, .SHIFT_LEFT, .SHIFT_RIGHT, .PERCENT, .PERCENT_PERCENT: return true
	}
	return false
}

_left_error_msg :: proc(op: TokenType) -> string {
	#partial switch op {
	case .OR: return "Cannot perform bitwise OR on a fractional number"
	case .XOR: return "Cannot perform bitwise XOR on a fractional number"
	case .AND: return "Cannot perform bitwise AND on a fractional number"
	case .SHIFT_LEFT: return "Cannot perform left shift on a fractional number"
	case .SHIFT_RIGHT: return "Cannot perform right shift on a fractional number"
	case .PERCENT, .PERCENT_PERCENT: return "Cannot perform modulo on a fractional number"
	}
	return "Invalid fractional operand"
}

_right_error_msg :: proc(op: TokenType) -> string {
	#partial switch op {
	case .OR: return "Cannot perform bitwise OR using a fractional number"
	case .XOR: return "Cannot perform bitwise XOR using a fractional number"
	case .AND: return "Cannot perform bitwise AND using a fractional number"
	case .SHIFT_LEFT: return "Cannot perform left shift using a fractional number"
	case .SHIFT_RIGHT: return "Cannot perform right shift using a fractional number"
	case .PERCENT: return "Cannot perform modulo on a fractional number"
	case .PERCENT_PERCENT: return "Cannot perform modulo using a fractional number"
	}
	return "Invalid fractional operand"
}

_shift_neg_error_msg :: proc(op: TokenType) -> string {
	if op == .SHIFT_LEFT {
		return "Cannot perform left shift using a negative number"
	}
	return "Cannot perform right shift using a negative number"
}

_eval_binary :: proc(op: TokenType, left: f64, right: f64) -> f64 {
	#partial switch op {
	case .PLUS: return left + right
	case .MINUS: return left - right
	case .STAR: return left * right
	case .SLASH: return left / right
	case .AND: return f64(int(left) & int(right))
	case .OR: return f64(int(left) | int(right))
	case .XOR: return f64(int(left) ~ int(right))
	case .PERCENT: return f64(int(left) % int(right))
	case .PERCENT_PERCENT: return f64(int(left) %% int(right))
	case .SHIFT_LEFT: return f64(u64(left) << uint(right))
	case .SHIFT_RIGHT: return f64(u64(left) >> uint(right))
	}
	return 0
}

// odinfmt: disable
_check_binary_op :: proc(p: ^Parser, op: TokenType, right: Parsed_Expr) -> bool {
	#partial switch op {
	case .SLASH:
		if right.val == 0 {
			p.error = _format_token_error(p.scanner, right.tok, "Division by zero")
			p.had_error = true
			return false
		}
	case .PERCENT, .PERCENT_PERCENT:
		if int(right.val) == 0 {
			p.error = _format_token_error(p.scanner, right.tok, "Modulo by zero")
			p.had_error = true
			return false
		}
	case .SHIFT_LEFT, .SHIFT_RIGHT:
		if right.val < 0 || right.val >= 64 {
			p.error = _format_token_error( p.scanner, right.tok, "Shift count must be between 0 and 63")
			p.had_error = true
			return false
		}
	}

	return true
}
// odinfmt: enable

_parse_precedence :: proc(p: ^Parser, min_prec: Precedence) -> Parsed_Expr {
	prefix_tok := p.current
	_advance_parser(p)

	left := _prefix(p, prefix_tok)
	if p.had_error { return {} }

	for {
		prec := _infix_precedence(p.current.type)
		(prec != .NONE && prec >= min_prec) or_break

		op_tok := p.current
		_advance_parser(p)

		if _requires_whole(op_tok.type) && left.is_fractional {
			p.error = _format_token_error(p.scanner, left.tok, _left_error_msg(op_tok.type))
			p.had_error = true
			return {}
		}

		next_min := Precedence(u8(prec) + 1)
		right := _parse_precedence(p, next_min)
		if p.had_error { return {} }

		if _requires_whole(op_tok.type) && right.is_fractional {
			p.error = _format_token_error(p.scanner, right.tok, _right_error_msg(op_tok.type))
			p.had_error = true
			return {}
		}

		if (op_tok.type == .SHIFT_LEFT || op_tok.type == .SHIFT_RIGHT) && right.is_negative {
			p.error = _format_token_error(p.scanner, right.tok, _shift_neg_error_msg(op_tok.type))
			p.had_error = true
			return {}
		}

		if !_check_binary_op(p, op_tok.type, right) { return {} }

		val := _eval_binary(op_tok.type, left.val, right.val)
		is_frac := left.is_fractional || right.is_fractional || op_tok.type == .SLASH

		left = Parsed_Expr {
			tok           = is_frac && right.is_fractional ? right.tok : left.tok,
			val           = val,
			is_fractional = is_frac,
			is_negative   = val < 0,
		}
	}

	return left
}

_prefix :: proc(p: ^Parser, tok: Token) -> Parsed_Expr {
	#partial switch tok.type {
	case .WHOLE_NUMBER, .FRACTIONAL_NUMBER:
		val, ok := strconv.parse_f64(tok.lexeme)
		if !ok {
			_parser_error(p, tok, "Invalid number")
			return {}
		}
		return Parsed_Expr {
			tok = tok,
			val = val,
			is_fractional = tok.type == .FRACTIONAL_NUMBER,
			is_negative = false,
		}
	case .MINUS, .PLUS:
		right := _parse_precedence(p, .UNARY)
		if p.had_error { return {} }

		is_neg := tok.type == .MINUS ? !right.is_negative : right.is_negative

		span_tok := tok
		if tok.type == .MINUS && right.tok.start > tok.start {
			end_idx := clamp(right.tok.start + len(right.tok.lexeme), 0, len(p.scanner.source))
			span_tok = Token {
				type   = tok.type,
				lexeme = p.scanner.source[tok.start:end_idx],
				start  = tok.start,
			}
		}

		val := tok.type == .MINUS ? -right.val : right.val

		return Parsed_Expr {
			tok = span_tok,
			val = val,
			is_fractional = right.is_fractional,
			is_negative = is_neg,
		}
	case .LEFT_PAREN:
		inner := _parse_precedence(p, .OR)
		if !_consume(p, .RIGHT_PAREN, "Expected ')' after expression") { return {} }
		return inner
	case .END:
		_parser_error(p, tok, "Expected operand after operator")
		return {}
	case:
		_parser_error(p, tok, "Unexpected token in prefix position")
		return {}
	}
}

parse_expression :: proc(p: ^Parser) -> (val: f64, ok: bool) {
	parsed := _parse_precedence(p, .OR)
	if p.had_error { return 0, false }

	if p.current.type != .END {
		if p.current.type == .RIGHT_PAREN {
			_parser_error(p, p.current, "Unmatched closing parenthesis")
		} else if p.current.type == .LEFT_PAREN ||
		   p.current.type == .WHOLE_NUMBER ||
		   p.current.type == .FRACTIONAL_NUMBER {
			_parser_error(p, p.current, "Expected operator before")
		} else {
			_parser_error(p, p.current, "Expected end of expression")
		}
		return 0, false
	}

	return parsed.val, true
}

eval_expr :: proc(source: string, print_error := false) -> (f64, bool) #optional_ok {
	parser := Parser{}
	init_parser(&parser, source)

	val, ok := parse_expression(&parser)
	if !ok && print_error { fmt.println(parser.error) }
	return val, ok
}
