# Expression_Evaluator
Parses a string representing an Odin expression and evaluates it to a f64.

### Example
```odin
	if val, ok := eval_expr("(4 << 1) * 30"); ok {
		fmt.println(val)
	}
```

To print an error if there is one add a true argument
```odin 
eval_expr("1 * 20 !", true)
``` 
```
Scanner Error - Unexpected rune '!':
'1 * 20 !'
        ^
```

```odin 
eval_expr("* 1 20", true)
``` 
```
Unexpected token in prefix position '*':
'* 1 20'
 ^
```

### Print Ast
To print the Ast add the compiler flag `-define:PRINT_AST=true`
