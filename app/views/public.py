"""Public pages: home, movie details + showtimes, seat map, booking."""
from datetime import date

from flask import Blueprint, abort, flash, g, redirect, render_template, request, session, url_for

from app.db import AppError
from app.services import accounts, bookings, catalog
from app.views import flash_app_error

bp = Blueprint("public", __name__)


@bp.route("/")
def home():
    language = request.args.get("language") or None
    genre_id = request.args.get("genre", type=int)
    return render_template(
        "home.html",
        movies=catalog.now_showing(g.city["city_id"], language, genre_id),
        coming=catalog.coming_soon(),
        genres=catalog.genres(),
        languages=catalog.languages(),
        selected_language=language,
        selected_genre=genre_id,
    )


@bp.route("/city", methods=["POST"])
def set_city():
    city = catalog.get_city(request.form.get("city_id", type=int) or 0)
    if city:
        session["city_id"] = city["city_id"]
    return redirect(request.referrer or url_for("public.home"))


@bp.route("/movie/<int:movie_id>")
def movie(movie_id):
    movie = catalog.get_movie(movie_id)
    if movie is None:
        abort(404)
    dates = catalog.show_dates(movie_id, g.city["city_id"])
    chosen = request.args.get("date")
    try:
        chosen = date.fromisoformat(chosen) if chosen else (dates[0] if dates else None)
    except ValueError:
        chosen = dates[0] if dates else None

    shows_by_cinema = {}
    if chosen:
        for show in catalog.showtimes(movie_id, g.city["city_id"], chosen):
            shows_by_cinema.setdefault((show["cinema_name"], show["address"]), []).append(show)

    review_state = None
    if g.customer:
        review_state = {
            "watched": accounts.has_watched(g.customer["customer_id"], movie_id),
            "mine": accounts.my_review(g.customer["customer_id"], movie_id),
        }
    return render_template(
        "movie.html", movie=movie, dates=dates, chosen=chosen,
        shows_by_cinema=shows_by_cinema,
        reviews=catalog.movie_reviews(movie_id),
        breakdown=catalog.rating_breakdown(movie_id),
        review_state=review_state,
    )


@bp.route("/show/<int:show_id>")
def show(show_id):
    show = catalog.get_show(show_id)
    if show is None:
        abort(404)
    # Seats ticked before signing in come back as ?seats=445,446 (see book()).
    kept = [int(s) for s in (request.args.get("seats") or "").split(",")
            if s.isdecimal() and len(s) <= 9]
    return render_template(
        "show.html", show=show,
        rows=catalog.seat_map(show_id),
        prices=catalog.seat_prices(show_id),
        methods=bookings.PAYMENT_METHODS,
        max_seats=bookings.MAX_SEATS_PER_BOOKING,
        kept_seats=set(kept[:bookings.MAX_SEATS_PER_BOOKING]),
    )


@bp.route("/show/<int:show_id>/book", methods=["GET", "POST"])
def book(show_id):
    if request.method == "GET":
        # This address is only the target of the "Pay & book" form. If it is
        # opened directly (page refresh, old link), show the seat map instead.
        return redirect(url_for("public.show", show_id=show_id))
    seat_ids = request.form.getlist("seat_id")
    if g.customer is None:
        # Not signed in (or the session ended): sign in first, then come back
        # to the same seat map with the same seats still ticked.
        kept = ",".join(s for s in seat_ids if s.isdecimal())
        flash("Please sign in to book." + (" Your seats will stay selected." if kept else ""), "info")
        return redirect(url_for("account.login",
                                next=url_for("public.show", show_id=show_id, seats=kept or None)))
    try:
        booking_id = bookings.book_seats(
            customer_id=g.customer["customer_id"],
            show_id=show_id,
            seat_ids=seat_ids,
            method=request.form.get("method"),
        )
    except AppError as err:
        flash_app_error(err)
        return redirect(url_for("public.show", show_id=show_id))
    flash("Booking confirmed! Enjoy the movie.", "success")
    return redirect(url_for("account.booking", booking_id=booking_id))
