"""Customer pages: sign up, sign in, my bookings, cancel, reviews."""
from flask import Blueprint, abort, flash, g, redirect, render_template, request, session, url_for

from app import inr
from app.db import AppError
from app.services import accounts, bookings, catalog
from app.views import flash_app_error, login_required

bp = Blueprint("account", __name__)


@bp.route("/signup", methods=["GET", "POST"])
def signup():
    form = request.form
    if request.method == "POST":
        try:
            customer = accounts.create_customer(
                form.get("full_name"), form.get("email"), form.get("phone"),
                form.get("date_of_birth"), form.get("city_id", type=int),
            )
        except AppError as err:
            flash_app_error(err)
            return render_template("signup.html", form=form, cities=catalog.all_cities()), 400
        session["customer_id"] = customer["customer_id"]
        flash(f"Welcome to CineBook, {customer['full_name'].split()[0]}! Your account number is "
              f"#{customer['customer_id']}.", "success")
        return redirect(url_for("public.home"))
    return render_template("signup.html", form=form, cities=catalog.all_cities())


@bp.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        customer = accounts.find_by_email(request.form.get("email"))
        if customer is None:
            flash("No account found with that email.", "error")
            return render_template("login.html", demo=accounts.demo_accounts(),
                                   email=request.form.get("email")), 400
        session["customer_id"] = customer["customer_id"]
        flash(f"Signed in as {customer['full_name']}.", "success")
        target = request.args.get("next") or ""
        # only allow a path on this site (not "//other-site.com")
        safe = target.startswith("/") and not target.startswith(("//", "/\\"))
        return redirect(target if safe else url_for("public.home"))
    return render_template("login.html", demo=accounts.demo_accounts(), email="")


@bp.route("/logout", methods=["POST"])
def logout():
    session.pop("customer_id", None)
    flash("Signed out.", "info")
    return redirect(url_for("public.home"))


@bp.route("/my-bookings")
@login_required
def my_bookings():
    rows = bookings.my_bookings(g.customer["customer_id"])
    return render_template(
        "my_bookings.html",
        upcoming=[b for b in rows if b["is_upcoming"]],
        past=[b for b in rows if not b["is_upcoming"]],
        to_review=accounts.movies_to_review(g.customer["customer_id"]),
    )


@bp.route("/booking/<int:booking_id>")
@login_required
def booking(booking_id):
    row = bookings.get_booking(booking_id, g.customer["customer_id"])
    if row is None:
        abort(404)
    return render_template("booking.html", b=row)


@bp.route("/booking/<int:booking_id>/cancel", methods=["POST"])
@login_required
def cancel(booking_id):
    try:
        refund = bookings.cancel_booking(g.customer["customer_id"], booking_id)
    except AppError as err:
        flash_app_error(err)
    else:
        flash(f"Booking #{booking_id} cancelled. {inr(refund)} will be refunded.", "success")
    return redirect(url_for("account.my_bookings"))


@bp.route("/movie/<int:movie_id>/review", methods=["POST"])
@login_required
def save_review(movie_id):
    try:
        accounts.save_review(g.customer["customer_id"], movie_id,
                             request.form.get("rating"), request.form.get("comment"))
    except AppError as err:
        flash_app_error(err)
    else:
        flash("Thanks! Your review is saved and the movie rating was updated.", "success")
    return redirect(url_for("public.movie", movie_id=movie_id) + "#reviews")


@bp.route("/movie/<int:movie_id>/review/delete", methods=["POST"])
@login_required
def delete_review(movie_id):
    accounts.delete_review(g.customer["customer_id"], movie_id)
    flash("Your review was deleted.", "info")
    return redirect(url_for("public.movie", movie_id=movie_id) + "#reviews")
