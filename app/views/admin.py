"""Admin pages (no login in this demo): dashboard, movies, show schedule."""
from datetime import date

from flask import Blueprint, abort, flash, redirect, render_template, request, url_for

from app.db import AppError
from app.services import admin, catalog, sql_lab
from app.views import flash_app_error

bp = Blueprint("admin", __name__)


@bp.route("/")
def dashboard():
    reports = {}
    for qid in ("Q09", "Q10", "Q12", "Q13", "Q15"):          # same SQL as DE/sql/03_queries.sql
        q = sql_lab.get_query(qid)
        reports[qid] = {"query": q, "result": sql_lab.run(q)}
    return render_template("admin/dashboard.html", kpis=admin.kpis(), reports=reports,
                           next24=admin.next_24h_occupancy(), checks=admin.integrity_checks())


# --- movies -------------------------------------------------------------------
@bp.route("/movies")
def movies():
    return render_template("admin/movies.html", movies=admin.list_movies())


@bp.route("/movies/new", methods=["GET", "POST"])
def movie_new():
    if request.method == "POST":
        try:
            movie_id = admin.save_movie(request.form, request.form.getlist("genre_id"))
        except AppError as err:
            flash_app_error(err)
            return render_template("admin/movie_form.html", movie=request.form, genre_ids=[
                int(x) for x in request.form.getlist("genre_id")], genres=catalog.genres(), is_new=True), 400
        flash("Movie added.", "success")
        return redirect(url_for("admin.movies") + f"#movie-{movie_id}")
    return render_template("admin/movie_form.html", movie={}, genre_ids=[], genres=catalog.genres(), is_new=True)


@bp.route("/movies/<int:movie_id>/edit", methods=["GET", "POST"])
def movie_edit(movie_id):
    movie = admin.movie_with_genre_ids(movie_id)
    if movie is None:
        abort(404)
    if request.method == "POST":
        try:
            admin.save_movie(request.form, request.form.getlist("genre_id"), movie_id=movie_id)
        except AppError as err:
            flash_app_error(err)
            return redirect(url_for("admin.movie_edit", movie_id=movie_id))
        flash("Movie updated.", "success")
        return redirect(url_for("admin.movies") + f"#movie-{movie_id}")
    return render_template("admin/movie_form.html", movie=movie, genre_ids=movie["genre_ids"],
                           genres=catalog.genres(), is_new=False)


@bp.route("/movies/<int:movie_id>/delete", methods=["POST"])
def movie_delete(movie_id):
    try:
        row = admin.delete_movie(movie_id)
    except AppError as err:
        flash_app_error(err)
    else:
        if isinstance(row, dict):
            flash(f"Deleted '{row['title']}'.", "success")
    return redirect(url_for("admin.movies"))


# --- shows --------------------------------------------------------------------
@bp.route("/shows")
def shows():
    cinema_id = request.args.get("cinema", type=int)
    day = request.args.get("day") or None
    try:
        day = date.fromisoformat(day) if day else None
    except ValueError:
        day = None
    return render_template(
        "admin/shows.html",
        shows=admin.upcoming_shows(cinema_id, day),
        cinemas=admin.cinemas(), screens=admin.screens(), movies=admin.list_movies(),
        cinema_id=cinema_id, day=day,
    )


@bp.route("/shows", methods=["POST"])
def show_create():
    f = request.form
    try:
        row = admin.schedule_show(f.get("movie_id", type=int), f.get("screen_id", type=int),
                                  f.get("starts_at"), f.get("base_price"))
    except AppError as err:
        flash_app_error(err)
    else:
        flash(f"Show #{row['show_id']} scheduled: {row['starts_at']:%d %b %I:%M %p} to "
              f"{row['ends_at']:%I:%M %p} (end time calculated by the database).", "success")
    return redirect(url_for("admin.shows"))


@bp.route("/shows/<int:show_id>/delete", methods=["POST"])
def show_delete(show_id):
    try:
        admin.delete_show(show_id)
    except AppError as err:
        flash_app_error(err)
    else:
        flash(f"Show #{show_id} deleted.", "success")
    return redirect(request.referrer or url_for("admin.shows"))
