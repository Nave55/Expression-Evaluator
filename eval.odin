package eval

import "base:runtime"
import "core:fmt"
import "core:strconv"

PRINT_AST :: #config(PRINT_AST, false)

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

Parsed_Expr :: struct {
	expr:          ^Expr,
	tok:           Token,
	is_fractional: bool,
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

_parse_precedence :: proc(p: ^Parser, min_prec: Precedence) -> Parsed_Expr {
	prefix_tok := p.current
	_advance_parser(p)

	left := _prefix(p, prefix_tok)
	if left.expr == nil { return {} }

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
		if p.had_error {
			return {}
		}

		if _requires_whole(op_tok.type) && right.is_fractional {
			p.error = _format_token_error(p.scanner, right.tok, _right_error_msg(op_tok.type))
			p.had_error = true
			return {}
		}

		is_frac := left.is_fractional || right.is_fractional || op_tok.type == .SLASH
		left = Parsed_Expr {
			expr          = _new_expr(
				Binary_Expr{left = left.expr, op = op_tok.type, right = right.expr},
			),
			tok           = is_frac && right.is_fractional ? right.tok : left.tok,
			is_fractional = is_frac,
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
			expr = _new_expr(val),
			tok = tok,
			is_fractional = tok.type == .FRACTIONAL_NUMBER,
		}

	case .MINUS, .PLUS:
		right := _parse_precedence(p, .UNARY)
		if p.had_error { return {} }
		return Parsed_Expr {
			expr = _new_expr(Unary_Expr{op = tok.type, right = right.expr}),
			tok = tok,
			is_fractional = right.is_fractional,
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

parse_expression :: proc(p: ^Parser) -> ^Expr {
	parsed := _parse_precedence(p, .OR)
	if p.had_error { return nil }

	if p.current.type != .END {
		if p.current.type == .LEFT_PAREN ||
		   p.current.type == .WHOLE_NUMBER ||
		   p.current.type == .FRACTIONAL_NUMBER {
			_parser_error(p, p.current, "Expected operator before")
		} else {
			_parser_error(p, p.current, "Expected end of expression")
		}
		return nil
	}

	return parsed.expr
}

eval :: proc(expr: ^Expr) -> (num: f64, ok: bool) {
	if expr == nil {
		return 0, false
	}

	switch e in expr^ {
	case Number_Expr: return e, true

	case Unary_Expr:
		right := eval(e.right) or_return
		#partial switch e.op {
		case .MINUS: return -right, true
		case .PLUS: return right, true
		}

	case Binary_Expr:
		left := eval(e.left) or_return
		right := eval(e.right) or_return

		#partial switch e.op {
		case .PLUS: return left + right, true
		case .MINUS: return left - right, true
		case .STAR: return left * right, true
		case .AND: return f64(int(left) & int(right)), true
		case .OR: return f64(int(left) | int(right)), true
		case .XOR: return f64(int(left) ~ int(right)), true
		case .SLASH:
			(right != 0) or_return
			return left / right, true
		case .PERCENT:
			(int(right) != 0) or_return
			return f64(int(left) % int(right)), true
		case .PERCENT_PERCENT:
			(int(right) != 0) or_return
			return f64(int(left) %% int(right)), true
		case .SHIFT_LEFT:
			s := uint(right)
			(s < 64) or_return
			return f64(u64(left) << s), true
		case .SHIFT_RIGHT:
			s := uint(right)
			(s < 64) or_return
			return f64(u64(left) >> s), true
		}
	}

	return 0, false
}

print_ast :: proc(expr: ^Expr, indent := 0) {
	pad :: proc(n: int) {
		for _ in 0 ..< n {
			fmt.print("  ")
		}
	}

	if expr == nil {
		pad(indent)
		fmt.print("<nil>")
		return
	}

	pad(indent)
	switch e in expr^ {
	case Number_Expr: fmt.printf("(Number %v)", e)
	case Unary_Expr:
		fmt.printf("(UnaryOp %v\n", e.op)
		print_ast(e.right, indent + 1)
		fmt.print(")")
	case Binary_Expr:
		fmt.printf("(BinaryOp %v\n", e.op)
		print_ast(e.left, indent + 1)
		fmt.print("\n")
		print_ast(e.right, indent + 1)
		fmt.print(")")
	}
}

eval_expr :: proc(source: string, print_error := false) -> (val: f64, ok: bool) #optional_ok {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	parser := Parser{}
	init_parser(&parser, source)

	ast := parse_expression(&parser)

	if parser.had_error {
		if print_error { fmt.println(parser.error) }
		return 0, false
	}

	when PRINT_AST {
		print_ast(ast)
		fmt.println()
	}

	val, ok = eval(ast)
	if !ok && parser.had_error && print_error { fmt.println(parser.error) }
	return val, ok
}

main :: proc() {
	if val, ok := eval_expr("(4 << 2) + 20.5", true); ok {
		fmt.println(val)
	}
}
