"""Check the published static demo's resource policy without network access."""
from html.parser import HTMLParser
from pathlib import Path


class Demo(HTMLParser):
    def __init__(self):
        super().__init__()
        self.policy = {}
        self.referrer = None

    def handle_starttag(self, tag, values):
        attrs = dict(values)
        if tag == "meta" and attrs.get("http-equiv", "").lower() == "content-security-policy":
            for rule in attrs["content"].split(";"):
                if rule.strip():
                    name, *options = rule.split()
                    self.policy[name] = options
        if tag == "meta" and attrs.get("name") == "referrer":
            self.referrer = attrs["content"]
        if tag in ("script", "link", "img", "video", "track"):
            assert self.policy, "Place the CSP before loadable resources"
            for key in ("src", "href", "poster"):
                if key in attrs:
                    value = attrs[key]
                    assert not value.startswith("/") and ":" not in value
        assert not any(key.startswith("on") for key in attrs), "Use external scripts"
        if tag == "script":
            assert attrs.get("src"), "Inline scripts are blocked"


demo = Demo()
demo.feed((Path(__file__).resolve().parents[1] / "docs/index.html").read_text())
for blocked in ("default", "connect", "object", "frame", "worker"):
    assert demo.policy[blocked + "-src"] == ["'none'"]
for local in ("script", "style", "img", "font", "media"):
    assert demo.policy[local + "-src"] == ["'self'"]
assert demo.policy["form-action"] == demo.policy["base-uri"] == ["'none'"]
assert demo.referrer == "no-referrer"
print("Demo resource and referrer policies verified.")
