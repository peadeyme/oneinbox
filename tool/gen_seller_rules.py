"""K8 (24-12): the smart seller's rules live in ONE file, server/inzo/lib/seller_rules.json.
The app gets the same text as a Dart constant. Run after changing the file:
    python3 tool/gen_seller_rules.py
test/seller_test.dart fails when the two aren't the same."""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = (root / 'server/inzo/lib/seller_rules.json').read_text(encoding='utf-8')
assert "'''" not in src
(root / 'lib/ai/seller_rules.g.dart').write_text(
    "// Made by tool/gen_seller_rules.py from server/inzo/lib/seller_rules.json — change that file, not this one.\n"
    "const sellerRulesJson = r'''\n" + src + "''';\n", encoding='utf-8')
