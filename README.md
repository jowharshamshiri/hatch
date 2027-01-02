# hatch

HTML read into a tree as browsers read it, for a program that is no browser: a whole document or a fragment, at once or in pieces. And a tree written as HTML. The
tree is that of the can [nest](https://github.com/jowharshamshiri/nest).

```rattle
use hatch::HtmlError;
use nest::name::{self, Namespace};
use nest::node::Dom;

/// The document that `html` is, written as a parser understands it.
fn tidy(html: &[u8]) -> Result<String, HtmlError> {
    let mut dom = Dom::new();
    let document = hatch::parse(&mut dom, html)?;
    dom.take_effects();    // nest's notes on every change, for programs that act on them
    hatch::write(&dom, document)
}

/// What `html` is within a `div`.
fn tidy_part(html: &[u8]) -> Result<String, HtmlError> {
    let mut dom = Dom::new();
    let document = dom.create_document(true, b"text/html")?;
    let div = dom.create_element(document, Namespace::Html, None, name::ascii(b"div"))?;
    let fragment = hatch::parse_fragment(&mut dom, div, html)?;
    dom.take_effects();
    hatch::write(&dom, fragment)
}

// tidy(b"<p>Hi")? is "<html><head></head><body><p>Hi</p></body></html>"
// tidy_part(b"<p>One<p>Two & <b>more")? is "<p>One</p><p>Two &amp; <b>more</b></p>"
```

The tree is nest's, so your program needs both: `rack add hatch nest`.

- **hatch is no sanitizer.** It keeps scripts and all else that is dangerous. What it writes [may be read back as another tree](#what-is-not-read-back), in which text has become
  markup. A program that takes out what it does not trust has to know that part.
- **Any input gives a tree,** as in a browser, or an error that names a [limit](#limits). Mistakes in the markup are put right in silence.
- **Proved:** every function ends, does not panic and stays in bounds, whatever it is given. **Only tested:** that the tree is the HTML Standard's, on 9,038 cases. See
  [What is proved](#what-is-proved).

## Interface

```rattle
pub fn parse(dom: &mut Dom, html: &[u8]) -> Result<NodeId, HtmlError>;
pub fn parse_fragment(dom: &mut Dom, context: NodeId, html: &[u8]) -> Result<NodeId, HtmlError>;

pub fn write(dom: &Dom, node: NodeId) -> Result<String, HtmlError>;
pub fn write_children(dom: &Dom, node: NodeId) -> Result<String, HtmlError>;
pub fn write_utf16(dom: &Dom, node: NodeId, scripting: bool) -> Result<DomString, HtmlError>;
pub fn write_children_utf16(dom: &Dom, node: NodeId, scripting: bool) -> Result<DomString, HtmlError>;
pub fn write_shown(dom: &Dom, node: NodeId, scripting: bool, shown: Shown<'_>) -> Result<DomString, HtmlError>;
pub struct Shown<'a> { pub serializable: bool, pub roots: &'a [NodeId] }    // which shadow roots are written

pub struct Options;
impl Options {
    pub fn new() -> Options;                          // all of these off
    pub fn scripting(self, on: bool) -> Options;
    pub fn run_scripts(self, on: bool) -> Options;
    pub fn srcdoc(self, on: bool) -> Options;
    pub fn pause_in_scripts(self, on: bool) -> Options;
    pub fn shadow_roots(self, on: bool) -> Options;
    pub fn ask_for_custom(self, on: bool) -> Options;
}

pub struct Parser;
impl Parser {
    pub fn new(document: NodeId, options: Options) -> Parser;
    pub fn for_fragment(dom: &mut Dom, context: NodeId, options: Options) -> Result<Parser, HtmlError>;
    pub fn feed(&mut self, bytes: &[u8]) -> Result<(), HtmlError>;
    pub fn feed_str(&mut self, text: &str) -> Result<(), HtmlError>;
    pub fn feed_utf16(&mut self, text: &[u16]) -> Result<(), HtmlError>;
    pub fn end(&mut self);
    pub fn run(&mut self, dom: &mut Dom) -> Result<Progress, HtmlError>;
    pub fn step(&mut self, dom: &mut Dom) -> Result<Progress, HtmlError>;
    pub fn is_at_script(&self) -> bool;
    pub fn insert(&mut self, text: &[u16]) -> Result<(), HtmlError>;
    pub fn script_done(&mut self) -> Result<(), HtmlError>;
    pub fn begin_script(&mut self);
    pub fn wanted(&self) -> Option<&Wanted>;
    pub fn give(&mut self, dom: &Dom, element: NodeId, has_attributes: bool) -> Result<(), HtmlError>;
    pub fn custom_templates(&mut self, names: Rc<BTreeSet<DomString>>);   // the `is` values of custom elements that extend `template`: these fill no place
    pub fn open(&self) -> &[NodeId];
    pub fn position(&self) -> (u32, u32);
    pub fn declared_encoding(&self) -> Option<&str>;
    pub fn left_out(&self) -> &[NodeId];
    pub fn into_fragment(self, dom: &mut Dom) -> Result<NodeId, HtmlError>;
}

pub enum Progress { Token, NeedInput, Script(NodeId), Custom, Paused, Done }
pub struct Wanted { pub document: NodeId, pub local: DomString, pub is: Option<DomString>, pub attributes: Vec<Attribute> }
pub enum HtmlError { TooManyNodes, TooDeep, TooManyAttributes, TooMuchCopying, TooMuchPatching, InvalidContext, InvalidNode, Ended, NotAtScript, NotDone, Tree(Exception) }

pub const MAX_ATTRIBUTES: usize = 1024;
pub const MAX_OPEN: usize = 512;
pub const MAX_COPIED: usize = 16_777_216;
pub const MAX_PATCHING: usize = 16_777_216;
pub fn encoding_of_content(content: &str) -> Option<String>;

pub mod tokenizer;    // Tokenizer, Token, Tag, Text
```

## Reading at once

- **`parse`** takes bytes of UTF-8 and makes a new document. **`parse_fragment`** makes a DocumentFragment of what the bytes are within `context`: an element, or the contents
  of a template. A `<td>` counts in a `tr` and not in a `div`. The context's name, namespace and attributes, the forms around it and the mode of its document count, and
  nothing of it is changed.
- **After an error** the store has as many nodes as before.
- **The store:** nest never uses a released node's place again, so a program that reads many documents makes a new `Dom` for each.
- **Effects:** nest notes each change until `take_effects` takes the notes. Ordinary markup leaves 3 or 4 of them for each node. hatch leaves them, since some may be
  the program's own from before. Take them after each parse, and drop them if they are of no use.
- **Scripts** are never run. Those of a fragment are marked as started, as `innerHTML` does.

## Reading in pieces

```rattle
/// Reads a document from its pieces. In place of them could be a file or a connection.
#[partial]
fn read(dom: &mut Dom, pieces: &[&[u8]]) -> Result<NodeId, HtmlError> {
    let document = dom.create_document(true, b"text/html")?;
    let mut parser = Parser::new(document, Options::new());
    let mut rest = pieces.iter();
    loop {
        match parser.run(dom)? {
            Progress::NeedInput => match rest.next() {
                Some(bytes) => parser.feed(bytes)?,
                None => parser.end(),
            },
            Progress::Script(_) => parser.script_done()?,
            Progress::Done => return Ok(document),
            Progress::Token | Progress::Custom | Progress::Paused => {}
        }
        dom.take_effects();
    }
}
```

| Part | What it does |
|---|---|
| `feed`, `feed_str`, `feed_utf16` | Add input, cut anywhere: the tree is the same. Only `feed` drops a byte order mark, and makes U+FFFD of each wrong sequence |
| `run` | Reads what there is, as far as the end of the next script |
| `step` | Reads one token, a run of characters being one, and gives `Token`. For a program that has something to do between two |
| `Script(element)` | The end of a `script`, which is in the tree. Do what is to be done, then call `script_done` |
| `insert` | At a script: text to be read before the rest, as `document.write` gives it. Until `script_done`, `run` and `step` read that and no further, and then give `NeedInput` |
| `begin_script` | Makes the place where the parser is one for `insert`, for a script that the program had put off |
| `wanted`, `give` | After `Custom`: the element that the parser is about to make, by its document, name, `is` value and attributes, and the one that your program made in its place. That one has the name, and with `has_attributes` off no parent and no attributes; else the error is `InvalidNode`. The parser puts it into the tree, and sets its attributes before if you did not. One that has a parent by then stays there, and what follows goes into it. One that has its own place within it by then, among its children, in its shadow tree or in its contents, stays out of the tree, and the parse goes on. Without `give` the next `run` makes a plain one, as it does for a constructor that failed |
| `open`, `position` | The open elements, outermost first; the line and the column, from 1, of what is read next. A column counts UTF-16 units |
| `declared_encoding` | The label in the first `meta` that has one that is not empty. **hatch reads UTF-8 only:** convert other bytes and begin again |
| `left_out` | Nodes that the parser made and found no place for, or took out of the tree, as `<template for>` does. A script may hold them, so they are the program's to release. Until then they count towards the store's limit, and keep `release_tree` from releasing the document. A number may be there twice, and the program may have given a node a place since. `parse` and `parse_fragment` release them |
| `into_fragment` | The fragment, after `Done`. Before that it releases what was read, and gives `NotDone`: so give up a fragment by it too |

After an error a `Parser` gives that error always, and the tree stays as far as it came.

| Option | On |
|---|---|
| `scripting` | The program runs scripts, so what is in `noscript` is text and no markup |
| `run_scripts` | A fragment's scripts are not marked as started: they may run once they are in a document |
| `srcdoc` | The document is that of an `iframe` with `srcdoc`, which needs no doctype to be out of quirks mode |
| `shadow_roots` | A `template` with `shadowrootmode` gives the element around it a shadow root with what is in the template, and is itself in `left_out`. It stays a template if the element may have none or has one, and at the top of a fragment. Off, as for `innerHTML`, it is a plain template |
| `ask_for_custom` | `Custom` tells that an HTML element is about to be made whose name may be a custom element's, or which has an `is` attribute, for a browser that has a constructor for it. Not in fragments, whose elements are made plain, nor for the copies that the parser makes of formatting elements |
| `pause_in_scripts` | `Paused` tells that something was put into a `script` in the middle of a token, for a browser that has to run it then. Call `run` again to go on |

## Writing

`write` gives the node and what is in it; `write_children` only what is in it. Of a document or a fragment both give the children. The forms with `_utf16` keep half of a surrogate pair,
which `String` cannot have: it is U+FFFD there. With `scripting`, what is in `noscript` is written as it is.

A shadow root is not written, unless `write_shown` is told to: it is then the first thing in its host, as the `template` that declares it. An element's `is` value is written as its `is` attribute if it has none.

| Node | Written |
|---|---|
| Element | `<name`, its attributes in order as ` name="value"`, escaped, `>`; what is in it; `</name>`, but for the void elements such as `br`. A template's contents as what is in it |
| Text, CDATA | With `&`, `<`, `>` and the no-break space escaped. As it is in `script`, `style`, `xmp`, `iframe`, `noembed`, `noframes` and `plaintext` |
| Comment, processing instruction, doctype | `<!--data-->`, `<?target data?>`, `<!DOCTYPE name>` |

### What is not read back

The HTML Standard writes these so that reading gives another tree. **Text can become markup that way, and not only in trees that a program made:** the parser itself makes
trees that are read back differently. From `<form><math><mtext></form><form><mglyph><style></math><img src=x>` it makes a `style` with a text in it, and no image. Written and read
again, that has an `img` element: a form within a form is dropped, so that `style` is MathML's, whose text is markup.

**The list is what is known, and may not be all.** A program that has to be sure does not write the tree that it has looked at. It reads the text that it will pass on, looks at that tree,
and passes on the text itself, as it was read. Whoever reads that has to read it in the same context, with scripting on or off as it was then, and by the rules that hatch follows:

- A browser that reads a whole document makes a shadow tree of a `template` with `shadowrootmode`, whose contents are then shown and whose scripts run. Here it is a plain template, unless
  `shadow_roots` is on. **Look at what is in templates as at anything else.**
- Older browsers know neither `<template for>` nor processing instructions: they read a template there, and comments.

| In the tree | Read back |
|---|---|
| **What ends early** | **The rest is markup** |
| A comment with `-->` or `--!>` in it, or one that begins with `>` or `->` | It ends there |
| A processing instruction with `>` in it | It ends there |
| A text in `script`, `style`, `xmp`, `iframe`, `noembed`, `noframes` or `noscript` with that element's end tag in it | The element ends there |
| The other way: a text in `script` with `<!--` and after it `<script`, and after that neither `</script` nor `-->`. **The parser itself makes one** of `<script><!--<script>x`, if the input ends there | The element does not end at its end tag. What follows is text in it, other whole scripts too, up to a `</script>` that has no `<script` of its own or comes after a `-->` |
| A name of an element or attribute with white space, `/`, `>` or `=` in it, an empty one, or one of an element that does not begin with an ASCII letter | Other names, or text |
| **What changes** | |
| A carriage return, in a text or a value. **The parser itself makes one of `&#13;`** | A line feed |
| U+0000 | Nothing, or U+FFFD |
| U+FEFF at the start of all that is written, given to `parse` or `feed` as bytes | Nothing: it is taken for a byte order mark |
| Half of a surrogate pair, by `write` | U+FFFD |
| A line break at the start of `pre`, `textarea` or `listing` | Nothing |
| Texts beside each other, an empty text, CDATA | One text, none, a text |
| White space at the start of a processing instruction's data | Nothing |
| A processing instruction whose target is `xml`, `xml-stylesheet` or no name of ASCII letters, digits, `-` and `_` | A comment |
| A doctype's identifiers, and with them the quirks mode; white space and capital letters in its name; a doctype within an element | Nothing; a shorter name, small letters; nothing |
| Capital letters in the name of an element or attribute; the element `image` | Small ones, but for the names that SVG and MathML write so; `img` |
| Two attributes that are written alike, such as `xml:lang` with and without a namespace | The first |
| The namespace of an attribute of an HTML element; that of an element of SVG or MathML that is not in an `svg` or a `math`; any other namespace | None; HTML's |
| What is in `noscript`, if only one side has scripting on; what comes after `plaintext` | Text for markup, or markup for text; its text |
| **What is not written** | |
| Children of a void element such as `br`. Children of a `template` itself, beside its contents | Nothing |
| Shadow roots, but for those that `write_shown` is told to write. Read back, these are shadow roots again with `shadow_roots` on, and templates without | Nothing |
| **What markup has no place for** | |
| Elements within each other that end each other: `p` in `p`, `a` in `a`, `li` in `li`, a heading in a heading, a form in a form, a button in a button, HTML in SVG, and others. **The parser itself makes some of these,** from tags in the wrong order | Beside each other, or fewer |
| A text or an element in a table beside its rows and cells | Before the table |
| Parts of a table outside of a table; `html`, `head` or `body` within an element | Their contents alone |
| A table without `tbody`; a document without `html`, `head` or `body`; white space before `head` | With them; without it |
| `<template for>` whose place is in the tree too | It fills the place |
| Trees over a [limit](#limits) | An error |

## Errors

| `HtmlError` | When |
|---|---|
| `TooManyNodes`, `TooDeep`, `TooManyAttributes`, `TooMuchCopying`, `TooMuchPatching` | A [limit](#limits) is reached |
| `InvalidContext` | The context is no element and no template's contents; or `into_fragment` of a parser for a document |
| `InvalidNode` | The number names no node; or, for a parser, no HTML document; or, for `give`, no element that is wanted; or, for writing, an `Attr` |
| `Ended` | Input after `end` |
| `NotAtScript` | `insert` or `script_done`, and the parser is at no script |
| `NotDone` | `into_fragment` before the end |
| `Tree(exception)` | nest refused a change. That is so after the program changed the tree under the parser in a way that it cannot go on from, such as releasing an open element. No input alone is known to bring it about |

An error holds nothing of the input.

## Limits

| Limit | Error | |
|---|---|---|
| Nodes: 100,000 in a store | `TooManyNodes` | Yours to choose, by `Dom::with_limit` |
| Depth: 256 ancestors | `TooDeep` | nest's. Browsers put deeper elements beside each other instead |
| Elements open at once: 512 | `TooDeep` | Each template's contents begin a depth of their own, and this bounds them together |
| Attributes of an element: 1,024 | `TooManyAttributes` | **The whole parse ends there, not only the tag.** Doubled ones count, and so do those that later `<html>` and `<body>` tags add |
| What copies of formatting elements hold: 16,777,216 characters for one parser | `TooMuchCopying` | In `<b><p>1</b>2` the `b` is made twice, with all its attributes. The names and values count, and 32 for each attribute |
| Nodes looked at for the places of `<template for>`: 16,777,216 for one parser | `TooMuchPatching` | |

- **The length of the input has no limit:** count what you feed.
- **Few bytes can make many nodes:** 1.7 kB of `<p><b id=1>x</p>`, each with another `id`, make 5,254. The limits on nodes and on copies bound that.
- **Memory:** 4 bytes for each character that is not read yet, and the tree. What was read is let go.
- **Time** grows with the input, and for each token with the depth. Each attribute of a tag is compared with those before it. `insert` copies all input that is not read yet, so many
  calls before a long rest cost the product of the two. On one ordinary machine, with proofs off:

  | Input | Time |
  |---|---|
  | 3.1 MB of paragraphs, 400,000 nodes | 0.34 s |
  | 49,000 templates beside each other | 0.06 s |
  | 49,000 elements in a table that have to go before it | 0.3 s |
  | `<b><div>`, 99,000 elements and `</b>`, which moves them all | 1.3 s |
  | 250 `<b>` within each other with 1,024 attributes each, 1.6 MB | 0.7 s |
  | Copies of formatting elements, or templates that look for places, until the limit | 0.5 s, 0.3 s |

  The third and the fourth grow with the square of the number, since the children of a node are a plain list. The limit on nodes bounds them too.

Nothing recurses on the input. A tree that a program made is written whatever its depth.

## Tokens without a tree

```rattle
let mut tokenizer = Tokenizer::new();
tokenizer.feed_str("<a href='/x'>")?;
while let Some(token) = tokenizer.next()? {
    // Token::StartTag(tag), whose name and attributes are in UTF-16
}
```

**A tokenizer alone does not read as a browser does.** Whether `<` begins a tag depends on the element. After the start tag of `script`, `style`, `title`, `textarea` and
the others that `Text` names, call `set_text` with how to read on, or their text gives tags that are none. `set_last_start_tag` says which end tag ends the text if the start tag was not in the input. If tags matter for safety,
use a `Parser`.

`next` gives `None` when it needs more input, and `Token::End` at the end, each time. One text may come as several tokens.

## What is proved

`rack build` checks these claims, with Rattle toolchain 0.33.440.

- **Total:** every function but the `Display` of errors ends, does not panic and stays in bounds, whatever it is given, and does nothing beside its result but allocate. Allocation can still fail
  when memory runs out.

**Only tested:**

- That tokens, trees and text are the standard's. `conformance/` runs hatch on 7,046 cases of tokens of
  [html5lib-tests](https://github.com/html5lib/html5lib-tests), and on 1,963 trees and 29 rows of written markup of [web-platform-tests](https://github.com/web-platform-tests/wpt).
- That pieces give what the whole gives: those tokens and trees are also read a character or a byte at a time, and one hard document is cut at each byte.
- That the parser comes to the end. It counts its steps, and would give `Tree(Exception::Corrupt)` if they ran out.

`tools/mutants.sh` breaks hatch in 131 places, one at a time, and a test or a case fails for each.

Rattle is experimental research software: a proof is checked by that toolchain, under the assumptions that the toolchain's proof report
states. A program built with proofs off has only the tests.

## Standard

The [HTML Standard](https://html.spec.whatwg.org/) at commit `da2035843288f2058aadf19d7b9bba80e7bc2502`: section 13.2, "Parsing HTML documents", 13.3, "Serializing HTML
fragments", and 13.4, "Parsing HTML fragments". SVG and MathML in HTML are read by its rules. `<template for>`, which fills a place that processing instructions mark, and processing
instructions in HTML are new there and may still change. Where hatch differs:

- The limits above.
- A declarative shadow root is made only with the option `shadow_roots`.
- There is no registry of custom elements: `shadowrootcustomelementregistry` is an attribute like any other, and each element that may be custom is asked about.
- The contents of `selectedcontent` stay as they are in the markup. The standard has steps of `select` and `option` that copy an option into it.
- The encoding is not guessed.

## What it does not do

- **Telling of mistakes in the markup.** The standard names them; hatch does not report any, so it is no checker.
- **Making HTML safe,** as said above.
- **Running scripts,** loading anything, or any behaviour of elements.
- **XML and XHTML,** other encodings than UTF-8, writing with less than all quotes and tags, or indented.

## Licence

Apache-2.0. The rules and tables are the HTML Standard's: `NOTICE` has its terms. The test files in `conformance/` have terms of their own, which are there, and are no part of the can.
