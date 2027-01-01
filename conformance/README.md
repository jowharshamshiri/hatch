# Conformance

`run.sh` runs hatch on the cases below, each whole and in the smallest pieces, and fails if one gives another result. It needs an installed Rattle toolchain
0.33.440.

| Files | Cases run | From |
|---|---|---|
| `html5lib/tokenizer/`, 13 files | all: 7,046, counting each for every state that it begins in | [html5lib-tests](https://github.com/html5lib/html5lib-tests), `tokenizer/` at `c5495c539ca8a79c3c5107f5f14010bcff9a35d5` |
| `wpt/parsing/`, 58 files | 1,963 of 1,967, of which 28 have scripting off | [web-platform-tests](https://github.com/web-platform-tests/wpt), `html/syntax/parsing/resources/` at `6b199f22bf686136202e5c769181b37d5eff4fea` |
| `wpt/parsing/scripted_*.dat`, 4 files | none of 6 | The same |
| `wpt/serializing/serializing.html` | the 29 rows of its table of markup | The same, `html/syntax/serializing-html-fragments/` |

Left out, and why:

- **The mistakes in the markup that cases name.** hatch reports none.
- **html5lib-tests' `xmlViolation.test`,** 4 cases: how to fit HTML's tokens to XML. That is no part of the HTML Standard.
- **html5lib-tests' `serializer/`,** 230 cases: choices such as leaving out tags and quotes, which the standard's algorithm does not have.
- **4 cases of `webkit02.dat` with `selectedcontent`:** the steps of `select` and `option`, not the parser, put its contents there.
- **The `scripted_*.dat` files:** their scripts have to run.
- **The rest of `serializing.html`** and the pages beside it: they are steps of a script on a tree. `src/tests.rt` has their rules.

`SHA256SUMS` pins each file. None of this folder is part of the can. `html5lib/LICENSE` and `wpt/LICENSE.md` hold the terms of the files beside them.
