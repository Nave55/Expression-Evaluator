package eval

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:strconv"

PRINT_AST :: #config(PRINT_AST, false)

// odinfmt: disable
TokenType :: enum u8 {
	PLUS,            // '+'
	MINUS,           // '-'
	SLASH,           // '/'
	STAR,            // '*'
	PERCENT,         // '%'
	PERCENT_PERCENT, // '%%'
	LEFT_PAREN,      // '('
	RIGHT_PAREN,     // ')'
	DOT,             // '.'
	AND,             // '&'
	OR,              // '|'
	XOR,             // '~'
	SHIFT_LEFT,      // '<<'
	SHIFT_RIGHT,     // '>>'
	NUMBER,          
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
	if _is_at_end(scanner) {
		return -1
	}

	return rune(scanner.source[scanner.current])
}

_peek_next :: proc(scanner: Scanner) -> rune {
	if _is_at_end(scanner, 1) {
		return -1
	}

	return rune(scanner.source[scanner.current + 1])
}

_match :: proc(scanner: ^Scanner, expected: rune) -> bool {
	if _is_at_end(scanner^) {
		return false
	}

	if rune(scanner.source[scanner.current]) != expected {
		return false
	}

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

	if _peek(scanner^) == '.' && _is_digit(_peek_next(scanner^)) {
		_advance(scanner)
		for _is_digit(_peek(scanner^)) {
			_advance(scanner)
		}
	}

	return _make_token(scanner, .NUMBER)
}

_scan_token :: proc(scanner: ^Scanner) -> Token {
	_skip_whitespace(scanner)
	scanner.start = scanner.current

	if _is_at_end(scanner^) {
		return _make_token(scanner, .END)
	}

	r := _advance(scanner)

	if _is_digit(r) {
		return _number(scanner)
	}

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
		if _match(scanner, '<') {
			return _make_token(scanner, .SHIFT_LEFT)
		}
		return _error_token(scanner^, _format_error(scanner^, r, "Unexpected token"))
	case '>':
		if _match(scanner, '>') {
			return _make_token(scanner, .SHIFT_RIGHT)
		}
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

Expr :: union {
	Number_Expr,
	Unary_Expr,
	Binary_Expr,
}

Number_Expr :: f64

Unary_Expr :: struct {
	op:    TokenType,
	right: ^Expr,
}

Binary_Expr :: struct {
	left:  ^Expr,
	op:    TokenType,
	right: ^Expr,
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
	if p.had_error {
		return
	}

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
	if p.had_error {
		return
	}

	p.previous = p.current
	p.current = _scan_token(&p.scanner)
	if p.current.type == .ERROR {
		p.error = p.current.lexeme
		p.had_error = true
	}
}

_consume :: proc(p: ^Parser, expected: TokenType, msg: string) -> bool {
	if p.had_error {
		return false
	}

	if p.current.type == expected {
		_advance_parser(p)
		return true
	}

	_parser_error(p, p.current, msg)
	return false
}

_new_expr :: proc(e: Expr) -> ^Expr {
	ptr := new(Expr, context.temp_allocator)
	ptr^ = e
	return ptr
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

_parse_precedence :: proc(p: ^Parser, min_prec: Precedence) -> ^Expr {
	prefix_tok := p.current
	_advance_parser(p)

	left := _prefix(p, prefix_tok)

	if left == nil {
		return nil
	}

	for {
		prec := _infix_precedence(p.current.type)
		if prec == .NONE || prec < min_prec {
			break
		}

		op_tok := p.current
		_advance_parser(p)

		next_min := Precedence(u8(prec) + 1)
		right := _parse_precedence(p, next_min)

		if p.had_error {
			return nil
		}

		left = _new_expr(Binary_Expr{left = left, op = op_tok.type, right = right})
	}

	return left
}

_prefix :: proc(p: ^Parser, tok: Token) -> ^Expr {
	#partial switch tok.type {
	case .NUMBER:
		val, ok := strconv.parse_f64(tok.lexeme)
		if !ok {
			_parser_error(p, tok, "Invalid number")
			return nil
		}
		return _new_expr(val)

	case .MINUS, .PLUS:
		right := _parse_precedence(p, .UNARY)
		if p.had_error {
			return nil
		}
		return _new_expr(Unary_Expr{op = tok.type, right = right})

	case .LEFT_PAREN:
		inner := _parse_precedence(p, .OR)
		if !_consume(p, .RIGHT_PAREN, "Expected ')' after expression") {
			return nil
		}
		return inner

	case .END:
		_parser_error(p, tok, "Expected operand after operator")
		return nil

	case:
		_parser_error(p, tok, "Unexpected token in prefix position")
		return nil
	}
}

parse_expression :: proc(p: ^Parser) -> ^Expr {
	expr := _parse_precedence(p, .OR)

	if p.had_error {
		return nil
	}

	if p.current.type != .END {
		if p.current.type == .LEFT_PAREN || p.current.type == .NUMBER {
			_parser_error(p, p.current, "Expected operator before")
		} else {
			_parser_error(p, p.current, "Expected end of expression")
		}
		return nil
	}

	return expr
}

_is_whole :: proc(x: f64) -> bool {
	return math.trunc(x) == x
}

_skip_ws_pos :: proc(s: Scanner) -> int {
	tmp := s
	_skip_whitespace(&tmp)
	return tmp.current
}

_eval_error :: proc(p: ^Parser, pos: int, val: f64, msg: string) {
	if p.had_error {
		return
	}

	s := p.scanner
	s.start = pos

	pad_buf: [256]byte
	clamped := clamp(pos, 0, max(0, len(s.source) - 1))
	pad_len := min(clamped + 1, len(pad_buf))
	for i in 0 ..< pad_len {
		pad_buf[i] = ' '
	}

	p.error = fmt.tprintf("%s '%v':\n'%s'\n%s^", msg, val, s.source, string(pad_buf[:pad_len]))
	p.had_error = true
}

eval :: proc(p: ^Parser, expr: ^Expr, pos := 0) -> (f64, bool) {
	if expr == nil {
		return 0, false
	}

	switch e in expr^ {
	case Number_Expr: return e, true

	case Unary_Expr:
		right, ok := eval(p, e.right, pos + 1)
		if !ok {
			return 0, false
		}
		#partial switch e.op {
		case .MINUS: return -right, true
		case .PLUS: return right, true
		}

	case Binary_Expr:
		left, lok := eval(p, e.left, pos)
		if !lok {
			return 0, false
		}

		op_len := (e.op == .PERCENT_PERCENT || e.op == .SHIFT_LEFT || e.op == .SHIFT_RIGHT) ? 2 : 1
		rpos := pos + 3 + op_len
		right, rok := eval(p, e.right, rpos)
		if !rok {
			return 0, false
		}

		#partial switch e.op {
		case .PLUS: return left + right, true
		case .MINUS: return left - right, true
		case .STAR: return left * right, true
		case .AND: return f64(int(left) & int(right)), true
		case .OR:
			if !_is_whole(left) {
				_eval_error(p, pos, left, "Cannot perform bitwise OR on a fractional number")
				return 0, false
			}
			if !_is_whole(right) {
				_eval_error(p, rpos, right, "Cannot perform bitwise OR using a fractional number")
				return 0, false
			}
			return f64(int(left) | int(right)), true
		case .XOR:
			if !_is_whole(left) {
				_eval_error(p, pos, left, "Cannot perform bitwise XOR on a fractional number")
				return 0, false
			}
			if !_is_whole(right) {
				_eval_error(p, rpos, right, "Cannot perform bitwise XOR using a fractional number")
				return 0, false
			}
			return f64(int(left) ~ int(right)), true
		case .SLASH:
			if right == 0 {
				return 0, false
			}
			return left / right, true
		case .PERCENT:
			if !_is_whole(left) {
				_eval_error(p, pos, left, "Cannot perform modulo on a fractional number")
				return 0, false
			}
			if !_is_whole(right) {
				_eval_error(p, rpos, right, "Cannot perform modulo on a fractional number")
				return 0, false
			}
			if int(right) == 0 {
				p.error = "Modulo by zero"
				p.had_error = true
				return 0, false
			}
			return f64(int(left) % int(right)), true
		case .PERCENT_PERCENT:
			if !_is_whole(left) {
				_eval_error(p, pos, left, "Cannot perform modulo on a fractional number")
				return 0, false
			}
			if !_is_whole(right) {
				_eval_error(p, rpos, right, "Cannot perform modulo using a fractional number")
				return 0, false
			}
			if int(right) == 0 {
				return 0, false
			}
			return f64(int(left) %% int(right)), true
		case .SHIFT_LEFT:
			if !_is_whole(left) {
				_eval_error(p, pos, left, "Cannot perform left shift on a fractional number")
				return 0, false
			}
			if !_is_whole(right) {
				_eval_error(p, rpos, right, "Cannot perform left shift using a fractional number")
				return 0, false
			}
			s := uint(right)
			if s >= 64 {
				return 0, false
			}
			return f64(u64(left) << s), true
		case .SHIFT_RIGHT:
			if !_is_whole(left) {
				_eval_error(p, pos, left, "Cannot perform right shift on a fractional number")
				return 0, false
			}
			if !_is_whole(right) {
				_eval_error(p, rpos, right, "Cannot perform right shift using a fractional number")
				return 0, false
			}
			s := uint(right)
			if s >= 64 {
				return 0, false
			}
			return f64(u64(left) >> s), true
		}
	}

	return 0, false
}

eval_expr :: proc(source: string, print_error := false) -> (val: f64, ok: bool) #optional_ok {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	parser := Parser{}
	init_parser(&parser, source)

	ast := parse_expression(&parser)

	if parser.had_error {
		if print_error {
			fmt.println(parser.error)
		}
		return 0, false
	}

	when PRINT_AST {
		print_ast(ast)
		fmt.println()
	}

	val, ok = eval(&parser, ast)
	if !ok && parser.had_error && print_error {
		fmt.println(parser.error)
	}

	return val, ok
}
