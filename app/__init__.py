"""CineBook - movie ticket booking web app (Flask + PostgreSQL)."""
import os
import secrets
from collections import OrderedDict
from datetime import date, datetime
from decimal import Decimal

import psycopg
from flask import Flask, g, render_template, request, session
from psycopg_pool import PoolTimeout

from app import db
from app.services import accounts, catalog

# SQL of the last POST action, shown on the page the user is redirected to.
_ACTION_SQL = OrderedDict()
_ACTION_TITLES = {
    "public.book": "Book seats (transaction)",
    "account.cancel": "Cancel booking (transaction)",
    "account.signup": "Sign up",
    "account.login": "Sign in",
    "account.save_review": "Save review (upsert)",
    "account.delete_review": "Delete review",
    "admin.movie_new": "Add movie (transaction)",
    "admin.movie_edit": "Update movie (transaction)",
    "admin.movie_delete": "Delete movie",
    "admin.show_create": "Schedule show",
    "admin.show_delete": "Delete show",
    "public.set_city": "Change city",
}


def inr(value):
    """Indian currency format: 1234567.5 -> Rs 12,34,567.50"""
    if value is None:
        return "-"
    value = Decimal(value)
    rupees = int(abs(value))
    paise = int((abs(value) - rupees) * 100 + Decimal("0.5"))
    digits = str(rupees)
    if len(digits) > 3:
        head, tail = digits[:-3], digits[-3:]
        groups = []
        while len(head) > 2:
            groups.insert(0, head[-2:])
            head = head[:-2]
        if head:
            groups.insert(0, head)
        digits = ",".join(groups + [tail])
    text = "₹" + digits + (f".{paise:02d}" if paise else "")
    return "-" + text if value < 0 else text


def create_app():
    app = Flask(__name__)
    app.config["SECRET_KEY"] = os.environ.get("SECRET_KEY", "dev-only-secret-change-me")
    db.open_pool()

    # ---- template helpers ----------------------------------------------------
    app.jinja_env.filters["inr"] = inr
    app.jinja_env.filters["dt"] = lambda v: v.strftime("%a, %d %b %Y · %I:%M %p") if v else ""
    app.jinja_env.filters["time"] = lambda v: v.strftime("%I:%M %p").lstrip("0") if v else ""
    app.jinja_env.filters["day"] = lambda v: v.strftime("%a %d %b") if v else ""
    app.jinja_env.filters["runtime"] = lambda m: f"{m // 60}h {m % 60:02d}m" if m else ""
    app.jinja_env.filters["hue"] = lambda n: (int(n) * 137) % 360
    app.jinja_env.globals["today"] = date.today

    # ---- per-request setup ---------------------------------------------------
    @app.before_request
    def load_user_and_city():
        g.sql_log = []
        g.customer = None
        if request.endpoint == "static":
            return
        if session.get("customer_id"):
            g.customer = accounts.get_customer(session["customer_id"])
            if g.customer is None:
                session.pop("customer_id", None)
        city = catalog.get_city(session["city_id"]) if session.get("city_id") else None
        if city is None:
            city = (catalog.get_city(g.customer["city_id"]) if g.customer and g.customer["city_id"]
                    else None) or catalog.default_city()
            session["city_id"] = city["city_id"]
        g.city = city
        g.view_sql_start = len(g.sql_log)     # statements after this point belong to the page/action itself

    @app.after_request
    def remember_action_sql(response):
        # After a form POST we redirect; keep its SQL so the next page can show it
        # (only if the action itself ran SQL - signing out, for example, runs none).
        entries = (g.get("sql_log") or [])[g.get("view_sql_start", 0):]
        if request.method == "POST" and response.status_code in (302, 303) and entries:
            token = secrets.token_hex(8)
            _ACTION_SQL[token] = {
                "title": _ACTION_TITLES.get(request.endpoint, request.endpoint),
                "entries": entries,
            }
            while len(_ACTION_SQL) > 200:
                _ACTION_SQL.popitem(last=False)
            session["last_action"] = token
        return response

    @app.context_processor
    def inject_globals():
        token = session.pop("last_action", None) if request.endpoint != "static" else None
        choices = []
        if request.endpoint != "static" and not g.get("db_down"):
            try:
                choices = catalog.cities_with_cinemas()
            except (PoolTimeout, psycopg.Error):
                choices = []                  # never let the navbar break an error page
        return {
            "customer": g.get("customer"),
            "current_city": g.get("city"),
            "city_choices": choices,
            "last_action": _ACTION_SQL.pop(token, None) if token else None,
            "now": datetime.now,
        }

    # ---- errors --------------------------------------------------------------
    @app.errorhandler(PoolTimeout)
    @app.errorhandler(psycopg.OperationalError)
    def database_down(exc):
        g.db_down = True
        return render_template("error.html", title="Database not reachable",
                               message="CineBook could not connect to PostgreSQL. Is the database running? "
                                       "Start it with:  docker compose up -d db",
                               detail=str(exc).strip() or type(exc).__name__), 503

    @app.errorhandler(404)
    def not_found(exc):
        return render_template("error.html", title="Page not found",
                               message="We could not find that page.", detail=None), 404

    @app.errorhandler(405)
    def method_not_allowed(exc):
        # e.g. the address of a form button (/booking/7/cancel) typed into the address bar
        return render_template("error.html", title="This page can't be opened directly",
                               message="This address is only used by a button on a form (it changes data). "
                                       "Please go back and use the button on the page.",
                               detail=None), 405, {"Allow": ", ".join(exc.valid_methods or ())}

    @app.errorhandler(500)
    def server_error(exc):
        return render_template("error.html", title="Something went wrong",
                               message="An unexpected error happened. Please go back and try again.",
                               detail=None), 500

    # ---- pages ---------------------------------------------------------------
    from app.views.account import bp as account_bp
    from app.views.admin import bp as admin_bp
    from app.views.lab import bp as lab_bp
    from app.views.public import bp as public_bp

    app.register_blueprint(public_bp)
    app.register_blueprint(account_bp)
    app.register_blueprint(admin_bp, url_prefix="/admin")
    app.register_blueprint(lab_bp, url_prefix="/sql-lab")
    return app
