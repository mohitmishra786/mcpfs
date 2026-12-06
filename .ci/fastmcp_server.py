from enum import Enum
from typing import Literal, Optional
from pydantic import BaseModel, Field
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("probe")

class Color(str, Enum):
    red = "red"
    blue = "blue"

class Point(BaseModel):
    x: int
    y: int = 0

@mcp.tool()
def opt_int(n: Optional[int] = None, s: Optional[str] = None) -> str:
    """Optional fields."""
    return f"n={n!r} s={s!r}"

@mcp.tool()
def lists(items: list[str], nums: list[int] = []) -> str:
    return f"items={items!r} nums={nums!r}"

@mcp.tool()
def enums(color: Color, mode: Literal["a", "b"] = "a") -> str:
    return f"color={color!r} mode={mode!r}"

@mcp.tool()
def nested(p: Point) -> str:
    return f"p={p!r}"

@mcp.tool()
def floaty(f: float, b: bool = False) -> dict:
    return {"f": f, "b": b}

@mcp.tool()
def no_args() -> str:
    return "ok"

@mcp.tool()
def big(n: int) -> str:
    return "x" * n

@mcp.tool()
def unicode_out() -> str:
    return "héllo ✓\n"

@mcp.tool()
def fails() -> str:
    raise ValueError("boom")

@mcp.resource("data://static/hello.txt")
def hello() -> str:
    return "hello\n"

@mcp.resource("data://static/bin", mime_type="application/octet-stream")
def binres() -> bytes:
    return bytes(range(256))

@mcp.resource("data://items/{item_id}")
def item(item_id: str) -> str:
    return f"item {item_id}\n"

@mcp.resource("file:///weird path/a b.txt")
def spaced() -> str:
    return "spaced\n"

@mcp.resource("data://dir")
def dirres() -> str:
    return "dir value\n"

@mcp.resource("data://dir/child")
def child() -> str:
    return "child\n"

@mcp.prompt()
def p() -> str:
    return "prompt"

if __name__ == "__main__":
    import sys
    if len(sys.argv) > 1 and sys.argv[1] == "http":
        mcp.settings.port = 8765
        mcp.run("streamable-http")
    else:
        mcp.run()
