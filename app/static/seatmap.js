// Seat selection: live summary of picked seats and total price.
// (The real price is calculated again by the database when booking.)
(function () {
  const form = document.getElementById("seat-form");
  if (!form) return;
  const max = parseInt(form.dataset.max, 10) || 10;
  const boxes = Array.from(form.querySelectorAll('input[name="seat_id"]'));
  const picked = document.getElementById("picked-seats");
  const total = document.getElementById("total");
  const button = document.getElementById("book-btn");
  const rupees = new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR", maximumFractionDigits: 0 });

  function refresh(changed) {
    let chosen = boxes.filter((b) => b.checked);
    if (chosen.length > max && changed) {
      changed.checked = false;
      chosen = boxes.filter((b) => b.checked);
      alert("You can book at most " + max + " seats in one booking.");
    }
    const sum = chosen.reduce((acc, b) => acc + parseFloat(b.dataset.price), 0);
    picked.textContent = chosen.length ? chosen.map((b) => b.dataset.label).join(", ") : "None selected";
    total.textContent = rupees.format(sum);
    if (button) {
      button.disabled = chosen.length === 0;
      button.textContent = chosen.length ? "Pay " + rupees.format(sum) + " & book" : "Pay & book";
    }
  }

  boxes.forEach((b) => b.addEventListener("change", () => refresh(b)));
  refresh();
})();
