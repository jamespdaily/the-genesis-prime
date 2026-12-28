"""Read a Gleam source file for move_functions.py and prove_move.py.

`parse(text)` gives the file's imports, its top-level items (functions, constants and types, each
with the comment lines directly above it) and, for each item, every name it reads from the module's
scope: a local name, a label and a field are not among them. It reads the source alone, so it
needs no build. It raises ParseError on a form it does not know.
"""

import dataclasses
import re

TOKEN = re.compile(
    r"(?P<comment>//[^\n]*)"
    r'|(?P<string>"(?:\\.|[^"\\])*")'
    # A tuple index, as in `pair.0.name`: its `.` belongs to no float.
    r"|(?P<index>(?<=[A-Za-z0-9_)\]}]\.)\d+)"
    r"|(?P<number>0x[0-9a-fA-F_]+|0b[01_]+|0o[0-7_]+|\d[\d_]*(?:\.[\d_]*(?:e-?\d+)?)?)"
    r"|(?P<name>[a-z_][A-Za-z0-9_]*)"
    r"|(?P<upper>[A-Z][A-Za-z0-9_]*)"
    r"|(?P<punct>#\(|<<|>>|<=\.|>=\.|<>|\|>|->|<-|\.\.|==|!=|<=|>=|&&|\|\|"
    r"|\+\.|-\.|\*\.|/\.|<\.|>\.|[^\sA-Za-z0-9_])"
)

BINARY = frozenset(
    "|| && == != < <= > >= <. <=. >. >=. <> |> + - +. -. * *. / /. %".split()
)

PRELUDE_VALUES = frozenset({"True", "False", "Ok", "Error", "Nil"})
PRELUDE_TYPES = frozenset(
    {"Int", "Float", "String", "Bool", "List", "Result", "BitArray", "UtfCodepoint", "Nil"}
)


class ParseError(Exception):
    pass


@dataclasses.dataclass(frozen=True)
class Token:
    kind: str
    text: str
    start: int
    first_on_line: bool

    @property
    def end(self):
        return self.start + len(self.text)


@dataclasses.dataclass(frozen=True)
class Ref:
    """One read of a name of the module's scope.

    space is "value" (a function or constant), "constructor", "type" or "shorthand" (`label:`
    that reads the name of the label). qualifier is the import's alias, or None for a bare name;
    start is where the reference begins, its qualifier included.
    """

    space: str
    name: str
    start: int
    qualifier: str | None = None


@dataclasses.dataclass(frozen=True)
class Unqualified:
    space: str  # "value" or "type"
    name: str  # the name in the imported module
    alias: str  # the name it has here

    def text(self):
        prefix = "type " if self.space == "type" else ""
        renamed = f" as {self.alias}" if self.alias != self.name else ""
        return f"{prefix}{self.name}{renamed}"


@dataclasses.dataclass(frozen=True)
class Import:
    path: str
    alias: str
    renamed: bool
    unqualified: tuple
    start: int
    end: int


@dataclasses.dataclass
class Item:
    kind: str  # "fn", "const" or "type"
    name: str
    public: bool
    start: int  # the first comment or attribute line directly above, or the item itself
    keyword: int  # where `fn`, `const` or `type` (or `pub` before it) begins
    end: int  # the end of the last line the item is on
    refs: list
    bound: set
    constructors: list
    signature: list  # the refs of what a caller from another module sees of its types


@dataclasses.dataclass
class Module:
    text: str
    tokens: list
    comments: list
    imports: list
    items: list

    def aliases(self):
        return {i.alias: i.path for i in self.imports}


def lex(text):
    tokens, comments = [], []
    last_line_end = 0
    for match in TOKEN.finditer(text):
        first = "\n" in text[last_line_end : match.start()] or last_line_end == 0
        token = Token(match.lastgroup, match.group(), match.start(), first)
        if token.kind == "comment":
            comments.append(token)
        else:
            tokens.append(token)
            last_line_end = match.end()
    return tokens, comments


def is_negative_number_opening_a_line(token, following):
    """Whether `-` opens a line and touches the number after it: a negative number of its own,
    not a subtraction from the line above."""
    return (
        token.text == "-"
        and token.first_on_line
        and following.kind == "number"
        and following.start == token.end
    )


class Parser:
    def __init__(self, text):
        self.text = text
        self.tokens, self.comments = lex(text)
        self.at = 0
        self.aliases = set()
        self.refs = []
        self.bound = set()

    # -- tokens

    def peek(self, offset=0):
        i = self.at + offset
        return self.tokens[i].text if i < len(self.tokens) else ""

    def kind(self, offset=0):
        i = self.at + offset
        return self.tokens[i].kind if i < len(self.tokens) else ""

    def take(self):
        if self.at >= len(self.tokens):
            raise ParseError("the file ends inside a definition")
        token = self.tokens[self.at]
        self.at += 1
        return token

    def eat(self, text):
        if self.peek() == text:
            self.at += 1
            return True
        return False

    def expect(self, text):
        token = self.take()
        if token.text != text:
            line = self.text.count("\n", 0, token.start) + 1
            raise ParseError(f"line {line}: expected {text!r}, found {token.text!r}")
        return token

    def separated(self, closer, one):
        while not self.eat(closer):
            one()
            if not self.eat(","):
                self.expect(closer)
                return

    def ref(self, space, token, qualifier=None):
        name = self.take().text if qualifier else token.text
        self.refs.append(Ref(space, name, token.start, qualifier))

    def bind(self, names, name):
        if not name.startswith("_"):
            names.add(name)
            self.bound.add(name)

    # -- the module

    def module(self):
        imports, items = [], []
        first = None
        while self.at < len(self.tokens):
            token = self.tokens[self.at]
            if first is None:
                first = token
            if self.eat("@"):
                self.take()
                if self.eat("("):
                    self.separated(")", lambda: self.take())
                continue
            if token.text == "import":
                imports.append(self.import_())
            else:
                items.append(self.item(first))
            first = None
        return Module(self.text, self.tokens, self.comments, imports, items)

    def import_(self):
        start = self.expect("import").start
        path = [self.take().text]
        while self.eat("/"):
            path.append(self.take().text)
        unqualified = []
        if self.eat("."):
            self.expect("{")

            def one():
                space = "type" if self.eat("type") else "value"
                name = self.take().text
                alias = self.take().text if self.eat("as") else name
                unqualified.append(Unqualified(space, name, alias))

            self.separated("}", one)
        alias, renamed = path[-1], False
        if self.eat("as"):
            alias, renamed = self.take().text, True
        self.aliases.add(alias)
        end = self.tokens[self.at - 1].end
        return Import("/".join(path), alias, renamed, tuple(unqualified), start, end)

    def item(self, first):
        keyword = self.tokens[self.at].start
        public = self.eat("pub")
        self.eat("opaque")
        kind = self.take().text
        name = self.take().text
        self.refs, self.bound = [], set()
        constructors = []
        if kind == "fn":
            signature = self.function()
        elif kind == "const":
            if self.eat(":"):
                self.type_()
            self.expect("=")
            self.expression(set())
            signature = [r for r in self.refs if r.space in ("type", "constructor")]
        elif kind == "type":
            constructors = self.type_definition()
            signature = self.refs
        else:
            line = self.text.count("\n", 0, keyword) + 1
            raise ParseError(f"line {line}: no definition starts with {kind!r}")
        last = self.tokens[self.at - 1].end
        end = self.text.find("\n", last)
        return Item(
            kind,
            name,
            public,
            self.comment_start(first.start),
            keyword,
            len(self.text) if end < 0 else end,
            self.refs,
            self.bound,
            constructors,
            list(signature),
        )

    def comment_start(self, start):
        line = self.text.rfind("\n", 0, start) + 1
        while line > 0:
            above = self.text.rfind("\n", 0, line - 1) + 1
            stripped = self.text[above : line - 1].strip()
            if not stripped.startswith("//") or stripped.startswith("////"):
                break
            line = above
        return line

    def function(self):
        scope = set()
        self.expect("(")
        self.separated(")", lambda: self.parameter(scope))
        if self.eat("->"):
            self.type_()
        signature = [r for r in self.refs if r.space == "type"]
        if self.eat("{"):
            self.statements(scope)
        return signature

    def parameter(self, scope):
        name = self.take().text
        if self.kind() == "name":
            name = self.take().text
        self.bind(scope, name)
        if self.eat(":"):
            self.type_()

    def type_definition(self):
        constructors = []
        if self.eat("("):
            self.separated(")", lambda: self.take())
        if self.eat("="):
            self.type_()
        elif self.eat("{"):
            while not self.eat("}"):
                if self.eat("@"):
                    self.take()
                    if self.eat("("):
                        self.separated(")", lambda: self.take())
                    continue
                constructors.append(self.take().text)
                if self.eat("("):
                    self.separated(")", self.field)
        return constructors

    def field(self):
        if self.kind() == "name" and self.peek(1) == ":":
            self.at += 2
        self.type_()

    def type_(self):
        token = self.tokens[self.at]
        if self.eat("#("):
            self.separated(")", self.type_)
        elif self.eat("fn"):
            self.expect("(")
            self.separated(")", self.type_)
            self.expect("->")
            self.type_()
        elif token.kind == "upper":
            self.at += 1
            self.ref("type", token)
            if self.eat("("):
                self.separated(")", self.type_)
        else:
            self.at += 1
            if self.eat("."):
                self.ref("type", token, token.text)
                if self.eat("("):
                    self.separated(")", self.type_)

    # -- statements and expressions

    def statements(self, scope):
        scope = set(scope)
        while not self.eat("}"):
            if self.eat("let"):
                asserted = self.eat("assert")
                names = set()
                self.pattern(names, scope)
                if self.eat(":"):
                    self.type_()
                self.expect("=")
                self.expression(scope)
                if asserted and self.eat("as"):
                    self.expression(scope)
                scope |= names
            elif self.eat("use"):
                names = set()
                while not self.eat("<-"):
                    self.pattern(names, scope)
                    if self.eat(":"):
                        self.type_()
                    self.eat(",")
                self.expression(scope)
                scope |= names
            elif self.eat("assert"):
                self.expression(scope)
                if self.eat("as"):
                    self.expression(scope)
            else:
                self.expression(scope)

    def expression(self, scope):
        self.unit(scope)
        while self.peek() in BINARY:
            # `-1` that opens a line is the next clause's pattern.
            token = self.tokens[self.at]
            if self.kind(1) and is_negative_number_opening_a_line(token, self.tokens[self.at + 1]):
                return
            self.at += 1
            self.unit(scope)

    def unit(self, scope):
        self.primary(scope)
        while True:
            if self.eat("("):
                self.separated(")", lambda: self.argument(scope))
            elif self.peek() == "." and self.kind(1) in ("name", "upper", "index"):
                self.at += 2
            else:
                return

    def argument(self, scope):
        if self.eat(".."):
            self.expression(scope)
        elif self.kind() == "name" and self.peek(1) == ":":
            label = self.take()
            self.at += 1
            if self.peek() in (",", ")"):
                if label.text not in scope:
                    self.refs.append(Ref("shorthand", label.text, label.start))
            else:
                self.expression(scope)
        else:
            self.expression(scope)

    def primary(self, scope):
        token = self.take()
        text = token.text
        if token.kind in ("number", "string"):
            return
        if text in ("-", "!"):
            self.unit(scope)
        elif text == "{":
            self.statements(scope)
        elif text == "#(":
            self.separated(")", lambda: self.expression(scope))
        elif text == "[":

            def element():
                self.eat("..")
                self.expression(scope)

            self.separated("]", element)
        elif text == "<<":
            self.separated(">>", lambda: self.segment(lambda: self.expression(scope), scope))
        elif text == "fn":
            inner = set(scope)
            self.expect("(")
            self.separated(")", lambda: self.parameter(inner))
            if self.eat("->"):
                self.type_()
            self.expect("{")
            self.statements(inner)
        elif text == "case":
            self.case(scope)
        elif text in ("panic", "todo"):
            if self.eat("as"):
                self.expression(scope)
        elif text == "echo":
            if self.peek() not in BINARY | {"}", ")", ",", "]", "", "as"}:
                self.expression(scope)
            if self.eat("as"):
                self.expression(scope)
        elif token.kind == "upper":
            self.ref("constructor", token)
        elif token.kind == "name":
            if text in scope or text.startswith("_"):
                return
            if text in self.aliases and self.peek() == "." and self.kind(1) in ("name", "upper"):
                self.at += 1
                space = "constructor" if self.kind() == "upper" else "value"
                self.ref(space, token, text)
            else:
                self.ref("value", token)
        else:
            line = self.text.count("\n", 0, token.start) + 1
            raise ParseError(f"line {line}: no expression starts with {text!r}")

    def segment(self, value, scope):
        value()
        if not self.eat(":"):
            return
        while True:
            if self.take().kind == "name" and self.eat("("):
                self.separated(")", lambda: self.expression(scope))
            if not self.eat("-"):
                return

    def case(self, scope):
        self.expression(scope)
        while self.eat(","):
            self.expression(scope)
        self.expect("{")
        while not self.eat("}"):
            names = set()
            self.pattern(names, scope)
            while self.eat(",") or self.eat("|"):
                self.pattern(names, scope)
            inner = scope | names
            if self.eat("if"):
                self.expression(inner)
            self.expect("->")
            self.expression(inner)

    # -- patterns

    def pattern(self, names, scope):
        self.pattern_unit(names, scope)
        while True:
            if self.eat("as"):
                self.bind(names, self.take().text)
            elif self.eat("<>"):
                self.pattern_unit(names, scope)
            else:
                return

    def pattern_unit(self, names, scope):
        token = self.take()
        text = token.text
        if token.kind in ("number", "string"):
            return
        if text == "-":
            self.take()
        elif text == "#(":
            self.separated(")", lambda: self.pattern(names, scope))
        elif text == "[":

            def element():
                if self.eat(".."):
                    if self.peek() == "]":
                        return
                self.pattern(names, scope)

            self.separated("]", element)
        elif text == "<<":
            self.separated(
                ">>",
                lambda: self.segment(lambda: self.pattern(names, scope), scope | names),
            )
        elif token.kind == "upper":
            self.ref("constructor", token)
            self.pattern_arguments(names, scope)
        elif token.kind == "name":
            if self.peek() == "." and self.kind(1) == "upper":
                self.at += 1
                self.ref("constructor", token, text)
                self.pattern_arguments(names, scope)
            else:
                self.bind(names, text)
        else:
            line = self.text.count("\n", 0, token.start) + 1
            raise ParseError(f"line {line}: no pattern starts with {text!r}")

    def pattern_arguments(self, names, scope):
        if not self.eat("("):
            return

        def one():
            if self.eat(".."):
                return
            if self.kind() == "name" and self.peek(1) == ":":
                label = self.take().text
                self.at += 1
                if self.peek() in (",", ")"):
                    self.bind(names, label)
                    return
            self.pattern(names, scope)

        self.separated(")", one)


def parse(text):
    return Parser(text).module()
