#!/bin/bash
# Copyright 2026 The hatch contributors
# SPDX-License-Identifier: Apache-2.0

# Shows that hatch's tests find defects: breaks one thing in each of many copies of the can, and checks that the test named for it
# fails, or that a case of conformance/ does. The copies are packages of one build, which runs JOBS actions at a time (default 4).
#
#   tools/mutants.sh WORK [NAME...]
#
# WORK, which must not exist, gets the copies and the logs. NAMEs run only those mutants. The tests run with proofs off, since the
# contracts say nothing of results and the proofs would accept these defects.

set -euo pipefail
# Bytes and not characters: bash finds text in a large file many times faster so.
export LC_ALL=C
root=$(dirname "$(dirname "$(realpath "$0")")")
[ $# -ge 1 ] || { echo "usage: $0 WORK [NAME...]" >&2; exit 2; }
[ ! -e "$1" ] || { echo "error: $1 exists" >&2; exit 1; }
mkdir -p "$1"
work=$(realpath "$1")
shift
only=" $* "
names=()
tests=()

# copy NAME: a package with the can's code and the program of conformance/, whose proofs are off.
copy() {
  mkdir "$work/$1"
  cp -r "$root/src" "$root/specs" "$root/proofs" "$work/$1/"
  sed -E 's/^(rattle_library|rattle_test)\($/&\n    proved = False,/' "$root/BUILD.bazel" > "$work/$1/BUILD.bazel"
  sed -i 's/^    name = "hatch",$/&\n    visibility = ["\/\/visibility:public"],/' "$work/$1/BUILD.bazel"
  mkdir "$work/$1/cases"
  cp -r "$root/conformance/src" "$work/$1/cases/"
  cat > "$work/$1/cases/BUILD.bazel" <<END
load("@rattle//bazel:rules.bzl", "rattle_binary")

rattle_binary(name = "cases", proved = False, deps = ["//$1:hatch", "@nest//:nest", "@rattle//library/std"])
END
}

# mutant NAME TEST FILE OLD NEW: OLD must be in FILE exactly once. TEST is a test of src/tests.rt, or `tokens`, `trees` or `written`
# for those cases of conformance/.
mutant() {
  local name=$1 test=$2 file=$3 old=$4 new=$5 source none
  source=$(cat "$root/src/$file"; echo .)
  source=${source%.}
  none=${source//"$old"/}
  [ "$none" != "$source" ] || { echo "error: $name: $file has no such text" >&2; exit 1; }
  [ ${#none} = $((${#source} - ${#old})) ] || { echo "error: $name: $file has that text more than once" >&2; exit 1; }
  [[ $test =~ ^(tokens|trees|written)$ ]] || grep -F "fn $test()" "$root/src/tests.rt" > /dev/null || { echo "error: $name: there is no test $test" >&2; exit 1; }
  [ "$only" = "  " ] || [[ $only == *" $name "* ]] || return 0
  names+=("$name")
  tests+=("$test")
  copy "$name"
  printf '%s' "${source/"$old"/"$new"}" > "$work/$name/src/$file"
}

sed -E '/^local_path_override\($/,/^\)$/d' "$root/MODULE.bazel" > "$work/MODULE.bazel"
copy unbroken

# The input.
mutant bom-text bytes_are_decoded_and_lose_a_mark_that_text_keeps input.rt '        for &c in chars {
            self.push(c);' '        for &c in chars {
            self.push_decoded(c);'
mutant bom-again bytes_are_decoded_and_lose_a_mark_that_text_keeps input.rt '            self.started = true;
            return;' '            return;'
mutant text-ends-sequence bytes_are_decoded_and_lose_a_mark_that_text_keeps input.rt '        self.end_sequence();
        for &c in chars {' '        for &c in chars {'
mutant byte-again bytes_are_decoded_and_lose_a_mark_that_text_keeps input.rt '            // The byte is processed again, as the decoder'"'"'s "restore byte" says.
            self.decode_lead(byte);' ''
mutant last-sequence input_cut_anywhere_gives_the_same_tree input.rt '        self.end_sequence();
        self.closed = true;' '        self.closed = true;'
mutant cr-lf bytes_are_decoded_and_lose_a_mark_that_text_keeps input.rt '        if c == 0x0A && self.after_cr {' '        if false {'
mutant let-go-pos long_input_in_pieces_is_the_same_too input.rt '        self.chars = rest;
        self.pos = 0;' '        self.chars = rest;
        self.pos = 1;'
mutant insert-cr a_script_inserts_text_before_the_rest input.rt 'if !(c == 0x0A && after_cr) {' 'if true {'
mutant insert-order a_script_inserts_text_before_the_rest input.rt 'marks.push(mark.saturating_add(inserted));' 'marks.push(mark);'
mutant mark-stops the_parser_stops_at_each_script input.rt '            if at >= mark {
                return Next::Wait;' '            if false {
                return Next::Wait;'
mutant column a_step_is_one_token input.rt 'if c > 0xFFFF { 2 } else { 1 }' '1'
mutant line a_step_is_one_token input.rt 'self.line = self.line.saturating_add(1);' ''

# The tokenizer.
mutant self-closing tokens machine.rt 'self.tag.self_closing = true;' ''
mutant doubled-attribute tokens machine.rt '                self.dropped[n - 1] = true;' ''
mutant last-tag tokens machine.rt 'Some(name) => self.tag_is_end && same(&self.tag.name, name),' 'Some(_) => self.tag_is_end,'
mutant nul-rcdata tokens_without_a_tree machine.rt 'fn emit_chars(&mut self, text: &[u8]) {' 'fn emit_chars(&mut self, text: &[u8]) { if text.len() == 2 { return; }'
mutant bogus-instruction tokens machine.rt '        data.push(0x3F);' ''
mutant attribute-limit an_element_has_so_many_attributes machine.rt 'if self.tag.attributes.len() >= MAX_ATTRIBUTES {' 'if self.tag.attributes.len() > MAX_ATTRIBUTES {'
mutant crowded-goes-on an_element_has_so_many_attributes machine.rt '            if self.crowded {' '            if false {'
mutant token-sticky tokens_without_a_tree tokenizer.rt '                self.failed = Some(error);' ''
mutant token-quirks tokens tokenizer.rt 'force_quirks: d.force_quirks,' 'force_quirks: false,'
mutant token-closing tokens tokenizer.rt 'self_closing: tag.self_closing }' 'self_closing: false }'
mutant token-state tokens_without_a_tree tokenizer.rt 'Text::Rawtext => State::Rawtext,' 'Text::Rawtext => State::Rcdata,'
mutant token-ended tokens_without_a_tree tokenizer.rt '        if self.input.is_closed() {
            return Err(HtmlError::Ended);
        }
        self.input.feed(bytes);' '        self.input.feed(bytes);'

# The stack of open elements, formatting and where nodes go.
mutant scope-list trees tree.rt 'if scope == Scope::ListItem &&' 'if false &&'
mutant scope-button trees tree.rt 'if scope == Scope::Button &&' 'if false &&'
mutant noahs-ark trees tree.rt 'if count >= 3 {' 'if count >= 4 {'
mutant agency-rounds trees tree.rt 'let mut outer: u32 = 8;' 'let mut outer: u32 = 7;'
mutant agency-inner trees tree.rt 'if inner > 3 {' 'if inner > 4 {'
mutant agency-bookmark rules_that_few_cases_reach tree.rt '                if !bookmark_moved {' '                if false {'
mutant foster-before trees tree.rt '                        before = Some(last_node);' ''
mutant foster-template trees tree.rt 'if self.is_html_in(dom, self.open_at(i)?, &[b"template", b"table"])? {' 'if self.is_html_in(dom, self.open_at(i)?, &[b"table"])? {'
mutant reconstruct trees tree.rt '                if self.in_stack(*node) {
                    return Ok(());' '                if true {
                    return Ok(());'
mutant special-svg rules_that_few_cases_reach tree.rt 'Namespace::Svg => Ok(name::is(&e.local, b"foreignObject") || name::is(&e.local, b"desc") || name::is(&e.local, b"title")),' 'Namespace::Svg => Ok(false),'
mutant point-encoding trees tree.rt 'if is_html_encoding(&utf16(&a.value)) {' 'if false {'
mutant point-lookup rules_that_few_cases_reach tree.rt 'return Ok(self.integration_points.binary_search(&node).is_ok());' 'return Ok(self.integration_points.first() == Some(&node));'
mutant template-lookup rules_that_few_cases_reach tree.rt '                low = middle + 1;' '                high = middle;'
mutant too-deep a_deep_document_is_refused_and_leaves_nothing tree.rt '.saturating_add(tall) > MAX_DEPTH {' '.saturating_add(tall) > MAX_DEPTH + 1 {'
mutant open-limit open_elements_have_a_limit_over_all_templates tree.rt 'if self.open.len() >= MAX_OPEN {' 'if self.open.len() > MAX_OPEN {'
mutant copy-limit copies_of_formatting_elements_have_a_limit tree.rt '        self.copying -= cost;' ''
mutant copy-attributes copies_of_formatting_elements_have_a_limit tree.rt 'cost.saturating_add(ATTRIBUTE_COST)' 'cost'
mutant ark-sorted formatting_elements_are_alike_in_any_order_of_attributes tree.rt '        out.sort_unstable();' ''
mutant ark-attributes formatting_elements_are_alike_in_any_order_of_attributes tree.rt 'if same_element && *other_sorted == sorted {' 'if same_element {'
mutant innermost trees tree.rt 'if self.open.get(i) == Some(&node) {' 'if false {'
mutant too-many-nodes a_full_store_is_refused_and_leaves_nothing tree.rt 'Err(Exception::ResourceLimit) => Err(HtmlError::TooManyNodes),' 'Err(Exception::ResourceLimit) => Err(HtmlError::TooDeep),'
mutant patching-custom a_template_that_is_a_custom_element_fills_no_place tree.rt 'if is_custom || marker_name.len() == 0 {' 'if marker_name.len() == 0 {'
mutant patching-limit looking_for_places_has_an_end tree.rt '        self.patching -= 1;' ''
mutant patching-nested a_template_fills_the_place_of_its_name tree.rt 'nesting = nesting.saturating_add(1);' ''
mutant patching-loose a_template_fills_the_place_of_its_name tree.rt '                dom.remove(n, false)?;
                self.loose.push(n);' '                dom.remove(n, false)?;'
mutant srcdoc noscript_and_the_mode_follow_the_options tree.rt 'if self.srcdoc {' 'if false {'
mutant pause the_parser_pauses_where_it_puts_something_into_a_script tree.rt 'if self.pauses && self.is_in_script(dom, element)? {' 'if false && self.is_in_script(dom, element)? {'

# The insertion modes.
mutant quirks trees modes.rt 'let quirks = dom.document_data(self.document)?.mode == QuirksMode::Quirks;' 'let quirks = false;'
mutant limited-quirks noscript_and_the_mode_follow_the_options modes.rt 'self.set_quirks(dom, QuirksMode::LimitedQuirks)?;' ''
mutant heading trees modes.rt 'if self.current_is_in(dom, &[b"h1", b"h2", b"h3", b"h4", b"h5", b"h6"])? {' 'if false {'
mutant pre-newline trees modes.rt '            self.skip_newline = true;
            self.frameset_ok = false;' '            self.frameset_ok = false;'
mutant textarea-newline trees modes.rt '            self.skip_newline = true;
            self.tokenizer_state = Some(State::Rcdata);' '            self.tokenizer_state = Some(State::Rcdata);'
mutant form-in-form trees modes.rt 'if self.form.is_some() && !template_contents {' 'if false {'
mutant image trees modes.rt 'renamed.name = literal(b"img");' ''
mutant a-in-a trees modes.rt '                self.remove_active(existing);' ''
mutant select-in-select trees modes.rt '                self.pop_until_html(dom, &[b"select"])?;
                return Ok(Flow::Done);' '                return Ok(Flow::Done);'
mutant option-implied trees modes.rt 'self.generate_implied_end_tags_except(dom, b"optgroup")?;' ''
mutant ruby trees modes.rt 'self.generate_implied_end_tags_except(dom, b"rtc")?;' 'self.generate_implied_end_tags(dom, None)?;'
mutant end-p trees modes.rt 'if !self.name_in_scope(dom, b"p", Scope::Button)? {' 'if false {'
mutant end-form trees modes.rt '                self.remove_from_stack(dom, form)?;' '                self.pop_until_node(dom, form)?;'
mutant frameset-body trees modes.rt 'if !self.is_html(dom, second, b"body")? || !self.frameset_ok {' 'if !self.is_html(dom, second, b"body")? {'
mutant table-text trees modes.rt 'let mut all_space = !self.table_chars_begun;' 'let mut all_space = false;'
mutant table-hidden trees modes.rt '&& match attribute_value(t, b"type") { Some(v) => is_ignoring_case(v, b"hidden"), None => false } =>' '&& false =>'
mutant table-col trees modes.rt 'self.insert_html_element_named(dom, b"colgroup")?;' ''
mutant caption-marker trees modes.rt '                self.active.push(Entry::Marker);
                self.insert_html_element(dom, t)?;
                self.mode = Mode::InCaption;' '                self.insert_html_element(dom, t)?;
                self.mode = Mode::InCaption;'
mutant template-col trees modes.rt 'Tok::Start(t) if tag_is(&t.name, b"col") => Ok(self.switch_template_mode(Mode::InColumnGroup)),' 'Tok::Start(t) if tag_is(&t.name, b"col") => Ok(self.switch_template_mode(Mode::InTable)),'
mutant template-loose a_template_fills_the_place_of_its_name modes.rt '                        self.loose.push(template);
                        self.template_modes.pop();' '                        self.template_modes.pop();'
mutant merge-limit an_element_has_so_many_attributes modes.rt 'if attributes.len() >= MAX_ATTRIBUTES {' 'if false {'
mutant merge-present trees modes.rt '                    present = true;' ''
mutant svg-names trees modes.rt '                                local = name::ascii(to);' ''
mutant foreign-attribute trees modes.rt '                0 => Namespace::XLink,' '                0 => Namespace::Xml,'
mutant foreign-closing trees modes.rt '                    self.pop(dom)?;
                }
                Ok(Flow::Done)
            }
            Tok::End(t) if tag_is(&t.name, b"script") && match' '                }
                Ok(Flow::Done)
            }
            Tok::End(t) if tag_is(&t.name, b"script") && match'
mutant svg-in-annotation trees modes.rt 'if tag_is(&t.name, b"svg") && self.is_ns(dom, adjusted, Namespace::MathMl, b"annotation-xml")? {' 'if false {'
mutant cut-script a_scripts_state_says_what_made_it modes.rt 'ScriptState { already_started: true, ..state }' 'state'
mutant noscript-raw trees modes.rt 'if tag_is(n, b"noembed") || (tag_is(n, b"noscript") && !self.scripting_disabled) {' 'if tag_is(n, b"noembed") {'

# The parser.
mutant cdata trees parser.rt 'Some(node) => self.tree.parser_namespace(dom, node)? != Namespace::Html,' 'Some(_) => false,'
mutant context-form a_contexts_attributes_forms_and_mode_count parser.rt '            parser.tree.form = Some(node);' ''
mutant context-mode a_contexts_attributes_forms_and_mode_count parser.rt '    dom.set_mode(temp, dom.document_data(context_document)?.mode)?;' ''
mutant context-encoding a_contexts_attributes_forms_and_mode_count parser.rt 'parser.tree.integration_points.push(context);' ''
mutant context-template a_fragment_is_read_in_its_context parser.rt 'parser.tree.template_modes.push(Mode::InTemplate);' ''
mutant context-title a_fragment_is_read_in_its_context parser.rt 'parser.machine.state = State::Rcdata;' ''
mutant context-refused a_wrong_context_is_refused parser.rt '        _ => Err(HtmlError::InvalidContext),' '        _ => Ok((context, node.document)),'
mutant html-document a_wrong_context_is_refused parser.rt 'Ok(data) => if !data.html {' 'Ok(_) => if false {'
mutant sticky a_deep_document_is_refused_and_leaves_nothing parser.rt '                self.failed = Some(error);' ''
mutant not-done a_wrong_context_is_refused parser.rt '            dom.release_whole(made.temporary)?;
            return Err(HtmlError::NotDone);' '            return Err(HtmlError::NotDone);'
mutant fragment-temporary a_fragment_in_pieces_is_the_same parser.rt '        dom.release_whole(made.temporary)?;
        Ok(made.fragment)' '        Ok(made.fragment)'
mutant undone a_full_store_is_refused_and_leaves_nothing parser.rt '    for node in first..dom.capacity() {' '    for node in first..first {'
mutant left-out-released a_template_fills_the_place_of_its_name parser.rt '                release_left_out(dom, parser.left_out());' ''
mutant started a_scripts_state_says_what_made_it parser.rt 'parser.tree.script_target_is_document = !options.run_scripts;' ''
mutant run-async a_scripts_state_says_what_made_it parser.rt 'force_async: !is_async' 'force_async: true'
mutant stop-pops a_step_is_one_token parser.rt '            self.tree.pop(dom)?;' ''
mutant ended a_step_is_one_token parser.rt '        if self.input.is_closed() {
            return Err(HtmlError::Ended);
        }
        self.input.feed(bytes);' '        self.input.feed(bytes);'
mutant flush a_reference_waits_only_while_it_can_go_on parser.rt '            None => {
                self.tree.flush_pending_text(dom)?;' '            None => {'
mutant encoding-first a_declared_encoding_is_told parser.rt '        if self.encoding.is_some() {' '        if false {'
mutant encoding-semicolon a_declared_encoding_is_told parser.rt '} else if c == 0x3B {' '} else if false {'
mutant encoding-empty a_declared_encoding_is_told parser.rt 'if tag_is(&a.name, b"charset") && a.value.len() > 0 {' 'if tag_is(&a.name, b"charset") {'
mutant encoding-pragma a_declared_encoding_is_told parser.rt '        if says_type {' '        if true {'

# Writing.
mutant write-void what_is_written write.rt '                if serializes_as_void(dom, current)? {
                    continue;' '                if false {
                    continue;'
mutant write-void-children what_is_written write.rt '    if serializes_as_void(dom, node)? {
        return Ok(Vec::new());' '    if false {
        return Ok(Vec::new());'
mutant write-attribute-escape written write.rt 'if attribute_mode { ampersnake::attribute_escape(c) }' 'if false { ampersnake::attribute_escape(c) }'
mutant write-raw written write.rt '                                        raw = true;' ''
mutant write-raw-svg what_is_written write.rt '                            if pe.namespace.is_html() {' '                            if true {'
mutant write-noscript written write.rt 'if scripting && name::is(&pe.local, b"noscript") {' 'if false {'
mutant write-xlink written write.rt 'out.extend_from_slice(&name::ascii(b"xlink:"));' ''
mutant write-xmlns what_is_written write.rt 'if !name::is(&a.local, b"xmlns") {' 'if true {'
mutant write-prefix what_is_written write.rt '                    e.qualified_name()' '                    e.local.to_vec()'
mutant write-template a_document_is_read_and_written write.rt 'out.extend_from_slice(&name::ascii(b"</"));' 'out.extend_from_slice(&name::ascii(b"<"));'
mutant write-contents what_is_written write.rt 'Some(c) if e.is_html(b"template") => c,' 'Some(_) if false => current,'
mutant write-attr-node what_is_written write.rt '    if given.is_attr() {
        return Err(HtmlError::InvalidNode);
    }
    if given.is_document()' '    if given.is_document()'

# Shadow roots and custom elements.
mutant shadow-mode a_template_declares_the_shadow_root_of_the_element_around_it modes.rt '    if !is_open && !is_ignoring_case(mode, b"closed") {' '    if false {'
mutant shadow-off a_template_declares_the_shadow_root_of_the_element_around_it modes.rt 'if self.shadow_roots && dom' 'if dom'
mutant shadow-second a_template_declares_the_shadow_root_of_the_element_around_it modes.rt ' && dom.shadow_root(around)?.is_none() {' ' {'
mutant shadow-into a_template_declares_the_shadow_root_of_the_element_around_it modes.rt 'state.insertion_target = Some(root);' ''
mutant shadow-declarative a_declared_root_knows_that_it_is_and_leaves_its_template_out modes.rt 'dom.set_declarative(root, true)?;' ''
mutant custom-foreign the_program_makes_the_elements_that_may_be_custom tree.rt 'let may_be_custom = is_html && (' 'let may_be_custom = ('
mutant custom-copy the_program_makes_the_elements_that_may_be_custom tree.rt 'if may_be_custom && self.asks && !self.is_copying &&' 'if may_be_custom && self.asks &&'
mutant custom-given the_program_makes_the_elements_that_may_be_custom tree.rt 'if may_be_custom && !self.is_copying { self.given.take() } else { None }' 'if false { self.given.take() } else { None }'
mutant custom-above an_element_that_has_its_own_place_within_it_is_left_out tree.rt 'element.shadow_root.is_some() || element.template_contents.is_some()' 'element.template_contents.is_some()'
mutant custom-above-template an_element_that_has_its_own_place_within_it_is_left_out tree.rt 'element.shadow_root.is_some() || element.template_contents.is_some()' 'element.shadow_root.is_some()'
mutant custom-attributes the_program_makes_the_elements_that_may_be_custom tree.rt '        if !has_attributes {' '        if true {'
mutant custom-any the_program_makes_the_elements_that_may_be_custom parser.rt 'made.namespace.is_html() && made.local == wanted.local' 'made.namespace.is_html()'
mutant is-value an_is_value_is_kept_and_written tree.rt 'dom.set_is(plain, is)?;' ''
mutant write-is an_is_value_is_kept_and_written write.rt 'if dom.attribute_index_by_name(current, &name::ascii(b"is"))?.is_none() {' 'if true {'
mutant write-shown a_template_declares_the_shadow_root_of_the_element_around_it write.rt '(data.init.manual_slots, b" shadowrootslotassignment' '(false, b" shadowrootslotassignment'
mutant give-parent an_element_that_has_a_parent_already_stays_there parser.rt '(!has_attributes && (node.parent.is_some() || node.document != wanted.document))' 'node.parent.is_some() || node.document != wanted.document'
mutant give-parent-bare an_element_that_has_a_parent_already_stays_there parser.rt '(!has_attributes && (node.parent.is_some() || node.document != wanted.document))' 'false'
mutant insert-elsewhere an_element_that_has_a_parent_already_stays_there tree.rt '        if dom.node(element)?.parent.is_some() {' '        if false {'

status=0
(cd "$work" && "$root/tools/bazel.sh" test --keep_going --build_tests_only=false --jobs="${JOBS:-4}" --test_output=errors //...) > "$work/build.log" 2>&1 || status=$?
(cd "$work" && "$root/tools/bazel.sh" shutdown)

# The cases that each copy needs, several copies at a time. A defect may keep the parser from ending, so there is a time for each.
run_cases() {
  (cd "$root/conformance" && timeout 30 "$work/bazel-bin/$1/cases/cases" "$2") > "$work/$1/$2.log" 2>&1 || true
}
export -f run_cases
export root work
{
  for cases in tokens trees written; do echo unbroken $cases; done
  for i in "${!names[@]}"; do
    if [[ ${tests[i]} =~ ^(tokens|trees|written)$ ]]; then echo "${names[i]} ${tests[i]}"; fi
  done
} | xargs -P "${JOBS:-4}" -L 1 bash -c 'run_cases "$0" "$1"'

# passes NAME TEST: whether the test, or those cases, pass on that copy.
passes() {
  if [[ $2 =~ ^(tokens|trees|written)$ ]]; then
    grep -E "^$2: ([0-9]+) of \1 cases" "$work/$1/$2.log" > /dev/null
  else
    ! grep -E "$2.*(FAILED|failed)|(FAILED|failed).*$2" "$work/bazel-testlogs/$1/hatch_test/test.log" > /dev/null
  fi
}

# Without a defect every test has to pass, or a failure would say nothing. Bazel's status is 3 when only tests fail.
[ "$status" = 0 ] || [ "$status" = 3 ] || { echo "error: the build ended with $status and not with failed tests: see $work/build.log" >&2; exit 1; }
grep -E '^//unbroken:hatch_test .*PASSED' "$work/build.log" > /dev/null ||
  { echo "error: the tests do not pass on the code as it is: see $work/build.log" >&2; exit 1; }
for cases in tokens trees written; do
  passes unbroken $cases || { echo "error: the cases do not pass on the code as it is: see $work/unbroken/$cases.log" >&2; exit 1; }
done

missed=0
for i in "${!names[@]}"; do
  if passes "${names[i]}" "${tests[i]}"; then
    echo "MISSED  ${names[i]}: ${tests[i]} passes"
    missed=1
  else
    echo "found   ${names[i]}: ${tests[i]} fails"
  fi
done
[ $missed = 0 ] || exit 1
echo "every defect was found: ${#names[@]}"
