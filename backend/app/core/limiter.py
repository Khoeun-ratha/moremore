from slowapi import Limiter
from slowapi.util import get_remote_address
from starlette.requests import Request


def client_ip(request: Request) -> str:
    """Behind Firebase Hosting / Cloud Functions every request arrives from a
    Google proxy, so the socket address is the same for all users — key the
    rate limit on the original client from X-Forwarded-For instead."""
    forwarded = request.headers.get("x-forwarded-for", "")
    first = forwarded.split(",")[0].strip()
    return first or get_remote_address(request)


limiter = Limiter(key_func=client_ip)
