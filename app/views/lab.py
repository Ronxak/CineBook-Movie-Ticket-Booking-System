"""SQL Lab: run the 16 documented project queries from the browser."""
from flask import Blueprint, abort, render_template, request

from app.services import sql_lab

bp = Blueprint("lab", __name__)


@bp.route("/")
def index():
    return render_template("lab.html", queries=sql_lab.load_queries(), current=None, result=None)


@bp.route("/<qid>")
def run(qid):
    q = sql_lab.get_query(qid.upper())
    if q is None:
        abort(404)
    explain = request.args.get("explain") == "1"
    return render_template("lab.html", queries=sql_lab.load_queries(), current=q,
                           result=sql_lab.run(q, explain=explain), explain=explain)
