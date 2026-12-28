# Working on hatch

| Folder | Holds |
|---|---|
| `rack.toml.wstemplate` | The can's name, toolchain, description and needs. Each commit writes `rack.toml` from it, with the commit's version: change this file, not `rack.toml` |
| `rack.toml` | The can's manifest. `rack lock` writes `MODULE.bazel` and `BUILD.bazel` from it |
| `src/`, `specs/`, `proofs/` | The can's source, what its contracts say, and their proofs |
| `conformance/` | Cases of html5lib-tests and web-platform-tests, pinned by hash, and the program that runs them |
| `limits/` | A crate that proves that it only allocates, and calls every public function of hatch |
| `tools/` | `bazel.sh`, which builds those two from this repository, and `mutants.sh`, which breaks the can in many places and checks that the test named for each fails |

`rack lock` also fetches the cans that hatch needs, which `tools/bazel.sh` takes from `rack.lock`: run it first.

You need rack, the project tool of RattleRack, and its toolchain 0.27.376. Before a change is done:

```sh
rack lock && rack test        # every proof, and the tests
conformance/run.sh            # the standard's cases
(cd limits && ../tools/bazel.sh build //:limits)   # callers can prove their limits
tools/mutants.sh /tmp/hatch-mutants                # the tests find defects
```

The can holds `rack.toml`, `src/`, `specs/`, `proofs/`, `README.md`, `LICENSE` and `NOTICE`: `rack can list` shows what is in it.

If you change what a function does, change the defect in `tools/mutants.sh` that breaks it. If you add a public function, call it in `limits/src/lib.rt`: the can's own
proofs pass even if its callers cannot prove what they do. The first two examples of `README.md` are in `src/tests.rt`: change both.
