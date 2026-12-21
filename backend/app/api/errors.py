from typing import Any

from fastapi import HTTPException


def api_error(status: int, code: str, /, **details: Any) -> HTTPException:
    """The app turns `code` into a Sinhala or English message."""
    return HTTPException(status, {"code": code, **details})


def not_found() -> HTTPException:
    return api_error(404, "not_found")
