//! A small interpreter for the reverse-Polish scripts used by Flight Simulator cockpit behaviours.

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Num(f64),
    Str(String),
}

impl Value {
    pub fn num(&self) -> f64 {
        match self {
            Value::Num(n) => *n,
            Value::Str(s) => s.parse().unwrap_or(0.0),
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Op {
    Push(f64),
    Text(String),
    Read { kind: char, name: String, unit: String },
    Write { kind: char, name: String, unit: String, params: usize },
    If(Vec<Op>, Vec<Op>),
    Store(usize, bool),
    Load(usize),
    Word(String),
}

/// What a script can see and change.
pub trait Host {
    fn read(&mut self, kind: char, name: &str, unit: &str) -> Value;
    /// `args` are popped from the stack, last pushed first.
    fn write(&mut self, kind: char, name: &str, unit: &str, args: &[Value]);
}

fn tokens(code: &str) -> Vec<String> {
    let chars: Vec<char> = code.chars().collect();
    let mut out = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if c.is_whitespace() {
            i += 1;
        } else if c == '(' {
            let mut depth = 0;
            let start = i;
            while i < chars.len() {
                if chars[i] == '(' {
                    depth += 1;
                } else if chars[i] == ')' {
                    depth -= 1;
                    if depth == 0 {
                        break;
                    }
                }
                i += 1;
            }
            i = (i + 1).min(chars.len());
            out.push(chars[start..i].iter().collect());
        } else if c == '\'' {
            let start = i;
            i += 1;
            while i < chars.len() && chars[i] != '\'' {
                i += 1;
            }
            i = (i + 1).min(chars.len());
            out.push(chars[start..i].iter().collect());
        } else if c == '}' {
            out.push("}".into());
            i += 1;
        } else {
            let start = i;
            while i < chars.len() && !chars[i].is_whitespace() && chars[i] != '(' && chars[i] != '}' {
                i += 1;
                if chars[i - 1] == '{' {
                    break;
                }
            }
            out.push(chars[start..i].iter().collect());
        }
    }
    out
}

fn variable(token: &str) -> Option<Op> {
    let inner = token.strip_prefix('(')?.strip_suffix(')')?.trim();
    if inner.starts_with('*') {
        return None;
    }
    let (write, inner) = match inner.strip_prefix('>') {
        Some(rest) => (true, rest.trim()),
        None => (false, inner),
    };
    let (kind, rest) = inner.split_once(':')?;
    let kind = kind.trim().chars().next()?.to_ascii_uppercase();
    let mut rest = rest.trim();
    let mut params = 1;
    if kind == 'K' {
        if let Some((n, name)) = rest.split_once(':') {
            if let Ok(n) = n.parse() {
                params = n;
                rest = name;
            }
        }
    }
    let (name, unit) = match rest.split_once(',') {
        Some((n, u)) => (n.trim(), u.trim()),
        None => (rest, ""),
    };
    let (name, unit) = (name.to_owned(), unit.to_ascii_lowercase());
    Some(if write {
        Op::Write { kind, name, unit, params }
    } else {
        Op::Read { kind, name, unit }
    })
}

pub fn compile(code: &str) -> Result<Vec<Op>, String> {
    let list = tokens(code);
    let mut pos = 0;
    let ops = block(&list, &mut pos)?;
    if pos < list.len() {
        return Err(format!("unbalanced braces in: {code}"));
    }
    Ok(ops)
}

fn block(list: &[String], pos: &mut usize) -> Result<Vec<Op>, String> {
    let mut ops = Vec::new();
    while *pos < list.len() {
        let t = list[*pos].as_str();
        if t == "}" {
            return Ok(ops);
        }
        *pos += 1;
        if t.starts_with('(') {
            if let Some(op) = variable(t) {
                ops.push(op);
            } else if t.replace(' ', "") == "(>)" {
                ops.push(Op::Word("p".into()));
            } else if !t.starts_with("(*") {
                return Err(format!("unknown reference {t}"));
            }
        } else if let Some(text) = t.strip_prefix('\'') {
            ops.push(Op::Text(text.trim_end_matches('\'').to_owned()));
        } else if t == "if{" || t == "{" {
            // upstream has one script with the "if" missing; read it as intended
            let yes = block(list, pos)?;
            *pos += 1;
            let mut no = Vec::new();
            if list.get(*pos).map(|s| s == "els{").unwrap_or(false) {
                *pos += 1;
                no = block(list, pos)?;
                *pos += 1;
            }
            ops.push(Op::If(yes, no));
        } else if let Ok(n) = t.parse::<f64>() {
            ops.push(Op::Push(n));
        } else if let Some(n) = t.strip_prefix("sp").and_then(|n| n.parse().ok()) {
            ops.push(Op::Store(n, true));
        } else if let Some(n) = t.strip_prefix('s').and_then(|n| n.parse().ok()) {
            ops.push(Op::Store(n, false));
        } else if let Some(n) = t.strip_prefix('l').and_then(|n| n.parse().ok()) {
            ops.push(Op::Load(n));
        } else {
            const WORDS: &[&str] = &[
                "+", "-", "*", "/", "%", "==", "!=", "<", ">", "<=", ">=", "and", "or", "!", "&&",
                "||", "min", "max", "abs", "neg", "flr", "ceil", "near", "int", "?", "d", "p", "r",
                "scmi", "scmp", "slen", "ssub", "<<", ">>", "&", "|", "~", "^", "quit", "++", "--",
            ];
            let w = t.to_ascii_lowercase();
            if !WORDS.contains(&w.as_str()) {
                return Err(format!("unknown word {t}"));
            }
            ops.push(Op::Word(w));
        }
    }
    Ok(ops)
}

/// Runs a script and returns the value left on top of the stack (0 if none).
pub fn run(ops: &[Op], host: &mut dyn Host) -> f64 {
    let mut stack = Vec::new();
    let mut registers: [Value; 50] = std::array::from_fn(|_| Value::Num(0.0));
    exec(ops, host, &mut stack, &mut registers);
    stack.last().map(Value::num).unwrap_or(0.0)
}

fn exec(ops: &[Op], host: &mut dyn Host, st: &mut Vec<Value>, reg: &mut [Value; 50]) -> bool {
    fn pop(st: &mut Vec<Value>) -> Value {
        st.pop().unwrap_or(Value::Num(0.0))
    }
    for op in ops {
        match op {
            Op::Push(n) => st.push(Value::Num(*n)),
            Op::Text(s) => st.push(Value::Str(s.clone())),
            Op::Read { kind, name, unit } => st.push(host.read(*kind, name, unit)),
            Op::Write { kind, name, unit, params } => {
                let args: Vec<Value> = (0..*params).map(|_| pop(st)).collect();
                host.write(*kind, name, unit, &args);
            }
            Op::If(yes, no) => {
                let branch = if pop(st).num() != 0.0 { yes } else { no };
                if !exec(branch, host, st, reg) {
                    return false;
                }
            }
            Op::Store(n, take) => {
                let v = if *take {
                    pop(st)
                } else {
                    st.last().cloned().unwrap_or(Value::Num(0.0))
                };
                reg[*n % 50] = v;
            }
            Op::Load(n) => st.push(reg[*n % 50].clone()),
            Op::Word(w) => match w.as_str() {
                "quit" => return false,
                "!" => {
                    let a = pop(st).num();
                    st.push(Value::Num((a == 0.0) as i32 as f64));
                }
                "abs" | "neg" | "flr" | "ceil" | "near" | "int" | "~" | "++" | "--" => {
                    let a = pop(st).num();
                    st.push(Value::Num(match w.as_str() {
                        "abs" => a.abs(),
                        "neg" => -a,
                        "flr" => a.floor(),
                        "ceil" => a.ceil(),
                        "near" => a.round(),
                        "int" => a.trunc(),
                        "++" => a + 1.0,
                        "--" => a - 1.0,
                        _ => !(a as i64) as f64,
                    }));
                }
                "slen" => {
                    let a = pop(st);
                    let n = match a {
                        Value::Str(s) => s.len(),
                        _ => 0,
                    };
                    st.push(Value::Num(n as f64));
                }
                "ssub" => {
                    let i = pop(st).num() as usize;
                    let c = match pop(st) {
                        Value::Str(s) => s.bytes().nth(i).unwrap_or(0),
                        _ => 0,
                    };
                    st.push(Value::Num(c as f64));
                }
                "d" => {
                    let a = st.last().cloned().unwrap_or(Value::Num(0.0));
                    st.push(a);
                }
                "p" => {
                    pop(st);
                }
                "r" => {
                    let b = pop(st);
                    let a = pop(st);
                    st.push(b);
                    st.push(a);
                }
                "?" => {
                    let c = pop(st).num();
                    let no = pop(st);
                    let yes = pop(st);
                    st.push(if c != 0.0 { yes } else { no });
                }
                "scmi" | "scmp" => {
                    let text = |v: Value| match v {
                        Value::Str(s) => s,
                        Value::Num(n) => n.to_string(),
                    };
                    let (mut b, mut a) = (text(pop(st)), text(pop(st)));
                    if w == "scmi" {
                        a = a.to_ascii_lowercase();
                        b = b.to_ascii_lowercase();
                    }
                    st.push(Value::Num(a.cmp(&b) as i32 as f64));
                }
                _ => {
                    let b = pop(st).num();
                    let a = pop(st).num();
                    let flag = |x: bool| x as i32 as f64;
                    st.push(Value::Num(match w.as_str() {
                        "+" => a + b,
                        "-" => a - b,
                        "*" => a * b,
                        "/" => {
                            if b == 0.0 {
                                0.0
                            } else {
                                a / b
                            }
                        }
                        "%" => {
                            if b == 0.0 {
                                0.0
                            } else {
                                a % b
                            }
                        }
                        "==" => flag((a - b).abs() < 1e-9),
                        "!=" => flag((a - b).abs() >= 1e-9),
                        "<" => flag(a < b),
                        ">" => flag(a > b),
                        "<=" => flag(a <= b),
                        ">=" => flag(a >= b),
                        "and" | "&&" => flag(a != 0.0 && b != 0.0),
                        "or" | "||" => flag(a != 0.0 || b != 0.0),
                        "min" => a.min(b),
                        "max" => a.max(b),
                        "<<" => ((a as i64) << (b as i64 & 63)) as f64,
                        ">>" => ((a as i64) >> (b as i64 & 63)) as f64,
                        "&" => ((a as i64) & (b as i64)) as f64,
                        "|" => ((a as i64) | (b as i64)) as f64,
                        _ => ((a as i64) ^ (b as i64)) as f64,
                    }));
                }
            },
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    #[derive(Default)]
    struct Map(HashMap<String, f64>);
    impl Host for Map {
        fn read(&mut self, _: char, name: &str, _: &str) -> Value {
            Value::Num(*self.0.get(name).unwrap_or(&0.0))
        }
        fn write(&mut self, _: char, name: &str, _: &str, args: &[Value]) {
            self.0.insert(name.into(), args[0].num());
        }
    }

    #[test]
    fn toggles_and_branches() {
        let mut m = Map::default();
        let ops = compile("(L:X, Bool) ! (>L:X)").unwrap();
        run(&ops, &mut m);
        assert_eq!(m.0["X"], 1.0);
        let ops = compile("(L:X) if{ 5 (>L:Y) } els{ 6 (>L:Y) }").unwrap();
        run(&ops, &mut m);
        assert_eq!(m.0["Y"], 5.0);
        assert_eq!(run(&compile("2 3 + sp0 l0 l0 *").unwrap(), &mut m), 25.0);
    }
}
