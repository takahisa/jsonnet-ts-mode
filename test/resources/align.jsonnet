// Continuation lines that jsonnetfmt lines up with an earlier item.
// This file is jsonnetfmt output: re-indenting it must not change it.
local a = 1,
      b = 2,
      c = 3;
local f(x,
        y=1) = x;
local g = function(x,
                   y) x + y;
local o = { b(x): { c(y): y } };
local s = [1, 2, 3];
{
  // Arguments after `(' on the same line.
  call: f(1,
          y=2),
  nested: f(f(1,
              2), f(3,
                    4)),
  chain: std.map(function(x) x * 2,
                 std.filter(function(y) y > 1,
                            [1, 2, 3])),
  objarg: f(1,
            {
              b: 1,
            }),
  // `(' followed by a newline: one step.
  open: f(
    1,
    2
  ),
  methods: o.b(
    1
  ).c(
    2
  ),
  // Binary operators: line up with the first operand.
  sum: a +
       b * c +
       a,
  logic: a == 1 ||
         a == 2 ||
         a == 3,
  paren: 1 + (2 +
              3),
  strings: 'a' +
           'b',
  calls: f(1) +
         f(2),
  lead: a + a
        + a,
  own:
    a +
    b,
  inarray: [
    a +
    b,
  ],
  local x = a +
            2,
  // Objects joined by `+' keep one step of indentation.
  objects: {
    b: 1,
  } + {
    c: 2,
  },
  // Assert messages line up with the condition.
  assert a > 0 :
         'a must be positive',
  assert a > 0 &&
         b > 0 : 'msg',
  // Slices line up with the end of the first index.
  slice: s[0:
            1],
  slice2: s[10:
              1],
  // Other continuations: one step.
  cond: if a > b
  then 'x'
  else 'y',
  lambda: function(x)
    local y = x;
    y,
  err:
    error 'e',
  x: x,
}
