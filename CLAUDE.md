# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

SimpleIDML is a Python 3 (3.11+) library for manipulating Adobe InDesign IDML files (zip packages of XML). It is used in production at Le Figaro (FigaroClassifieds) to compose classified-ads magazine pages: a page template IDML gets sub-template IDMLs (the ads) inserted into it, and then XML content is imported into the result. Runtime dependencies: `lxml` and `suds-py3` (SOAP client for InDesign Server).

## Commands

Tests use `unittest` through a custom runner. Run them **from the `tests/` directory**: the runner adds `../src` to `sys.path` and walks `regressiontests/`.

```bash
cd tests
python runtests.py                                  # all tests
python runtests.py idml                             # one module (regressiontests/idml.py)
python runtests.py idml.IdmlTestCase                # one TestCase class
python runtests.py idml.IdmlTestCase.test_prefix    # one test method
make coverage                                       # what CI runs (coverage + lcov)
make coverage-report                                # coverage report in the terminal
```

Dev dependencies are in `requirements_dev.txt` (coverage, pylint, lxml, suds-py3). Lint and format with Ruff (config in `ruff.toml`, version pinned in CI): `ruff check .` and `ruff format .`. A PostToolUse hook (`.claude/hooks/ruff.sh`) already formats and fixes every edited `.py` file and reports the remaining errors. Prefer a commented `# noqa: <CODE> (reason)` over rewriting code whose side effects are intentional (lazy-loading attribute accesses, file objects kept open). CI (`.github/workflows/runtests.yml`) runs `ruff check`, `ruff format --check` and `make coverage` on Python 3.11, 3.12 and 3.13. A Vagrantfile (Debian + venv) is also available: `vagrant up && vagrant ssh`, then `cd tests && python runtests.py`.

The version number lives in two places, `setup.py` and `src/simple_idml/__init__.py` (`VERSION`). Release notes go in the "Revisions" section of `README.rst`.

## Architecture

Code is in `src/simple_idml/`:

- **`idml.py` — `IDMLPackage(zipfile.ZipFile)`**: the main API. It exposes lazily-computed properties (`spreads`, `stories`, `xml_structure`, `designmap`, `style`, `tags`, etc.) that are cached in `_attr` fields and reset by `init_lazy_references()`. The high-level operations are `prefix`, `insert_idml`, `import_xml`, `export_xml`/`export_as_tree`, `add_pages_from_idml`, `import_pdf`, `remove_content`, `merge_layers` and `add_note`.
- **`decorators.py` — `@use_working_copy`**: the key mechanism. A zip file cannot be edited in place, so mutating methods are decorated: the package is extracted into a temporary directory (`working_copy_path`), the method edits files on disk, then the directory is re-zipped over the original file and a **new `IDMLPackage` instance is returned**. Nested decorated calls reuse the existing working copy. While `working_copy_path` is set, `namelist()` reads from the directory instead of the zip. Consequences:
  - Callers must use `with pkg.prefix("x") as new_pkg:`, because the old instance is closed and replaced. Tests always work on copies of the files in `IDML/`.
  - Set `IDMLPackage.debug = True` to see the original exception traceback.
- **`components.py`**: one class per IDML XML part, all subclassing `IDMLXMLFile` (`Designmap`, `Spread`, `MasterSpread`, `Story`, `BackingStory`, `Style`, `StyleMapping`, `Graphic`, `Tags`, `Fonts`, `Preferences`). Each one reads from the working copy when there is one, and otherwise from the zip. It exposes an lxml `dom`, and changes are written back with `synchronize()`. `get_idml_xml_file_by_name()` maps a filename to the right class. `Page` wraps a page node of a spread (geometry, recto/verso, which page items belong to it). `XMLElement` is a `Proxy` over an lxml element that represents a tag of the XML structure, along with its content and its character style ranges.
- **XML structure**: InDesign's tagged XML structure is rebuilt from `XML/BackingStory.xml` and from the stories (through `XMLContent` references). Every insertion or import is targeted with XPath against this structure (for example `at="/Root/article[3]"`).
- **Prefixing**: before running `insert_idml()`, both packages must be `prefix()`ed so that `Self` IDs and story or spread filenames do not collide. `prefix_references()` rewrites the IDs in every XML part, and Story and Spread files are renamed. When you add support for a new reference attribute, it must be prefixed as well (see recent commits such as the gradient `StopColor`).
- **XML import flags** (constants in `__init__.py`): the attributes `simpleidml-setcontent` (`false`, `delete`, `clear`, `remove-previous-br`; several can be combined with commas), `simpleidml-ignorecontent` and `simpleidml-forcecontent` on the imported XML nodes control how `import_xml()` updates content. They are documented in `README.rst`.
- **`indesign/indesign.py` + `indesign/scripts/*.jsx`**: a SOAP client for InDesign Server (`save_as`, `export_package_as`). It copies a JSX script into a work directory shared with the server (either local or through FTP, using `ftp.py`) and runs it. In tests, suds and urllib are mocked (`tests/regressiontests/indesign.py`, with `SOAP/` fixtures).
- **`id_package.py`**: handles zipped InDesign "Packages" (fonts and links) and merges `AdobeFnt13.lst` files.
- **`src/scripts/`**: CLI entry points installed by `setup.py`. They are built on `commands.InDesignSoapCommand` (argparse).

## Tests

- `tests/regressiontests/*.py`: each module must define a `suite()` function, otherwise the runner ignores it. Test cases subclass `simple_idml.test.SimpleTestCase`, which provides `assertXMLEqual`.
- Fixtures: `IDML/` (sample `.idml` files, some also kept as extracted directories), `XML/` (files to import), `SOAP/`. Output is written to `$TMPDIR/simpleidml_tests/output`, which is cleaned in `setUp`.
- The `README.rst` examples and the regression tests are the reference for expected behaviour.

## Known debt (from `TODO`)

- `insert_idml()` could reuse the same working copy across its sub-steps.
- `insert_idml()` and `add_page()` copy every Story instead of only the required ones.
