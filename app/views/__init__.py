from functools import wraps
from urllib.parse import urlsplit

from flask import flash, g, redirect, request, url_for


def login_required(view):
    @wraps(view)
    def wrapper(*args, **kwargs):
        if g.get("customer") is None:
            flash("Please sign in first.", "info")
            return redirect(url_for("account.login", next=page_to_return_to()))
        return view(*args, **kwargs)
    return wrapper


def page_to_return_to():
    """The page to come back to after signing in.

    A form button's address (a POST URL such as /booking/7/cancel) cannot be
    opened with GET, so for a form we go back to the page the form was on.
    """
    if request.method in ("GET", "HEAD"):
        return request.path
    ref = urlsplit(request.referrer or "")
    if ref.netloc == request.host and ref.path.startswith("/"):
        return ref.path + ("?" + ref.query if ref.query else "")
    return url_for("public.home")


def flash_app_error(err):
    """Show an AppError; if it came from PostgreSQL, show the database's own words too."""
    flash(err.message, "error")
    if err.db_message:
        flash(err.db_message, "db")
