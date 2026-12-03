# Expression_Evaluator
Parses a string representing an Odin expression and evaluates it to a f64.

### Example
```odin
if val, ok := eval_expr("(4 << 1) * 30"); ok {
	fmt.println(val)
}

>> 240
```

To print an error if there is one add a true argument
```odin 
eval_expr("1 * 20 !", true)

>> Unexpected token '!':
   '20 * 30 !'
            ^
``` 

```odin 
eval_expr("* 1 20", true)

>> Unexpected token in prefix position '*':
   '* 1 20'
    ^
``` 

### Print Ast
To print the Ast add the compiler flag `-define:PRINT_AST=true`

```odin	
if val, ok := eval_expr("(2 + 2) / (-4 + 6)"); ok {
	fmt.println(val)
}

(BinaryOp SLASH
  (BinaryOp PLUS
    (Number 2)
    (Number 2))
  (BinaryOp PLUS
    (UnaryOp MINUS
      (Number 4))
    (Number 6)))

>> 2
```


### Valid Tokens
```odin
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
```
