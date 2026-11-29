import { transaction } from "../db/client";

export type CheckoutInput = { orderId: string; cardToken: string; priceCents: number };

const PAYMENTS_URL = "https://payments.example.com/v1/charges";

export async function checkout(input: CheckoutInput): Promise<{ chargeId: string }> {
  return transaction(async (tx) => {
    const { rows } = await tx.query("SELECT status FROM orders WHERE id = $1 FOR UPDATE", [input.orderId]);
    if (rows.length === 0) throw new Error("order not found");
    if (rows[0].status !== "pending") throw new Error("order is not pending");

    const response = await fetch(PAYMENTS_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${process.env.PAYMENTS_KEY}` },
      body: JSON.stringify({ source: input.cardToken, amount: input.priceCents, currency: "usd" }),
    });
    if (!response.ok) throw new Error(`charge failed: ${response.status}`);
    const charge = (await response.json()) as { id: string };

    await tx.query("UPDATE orders SET status = 'paid', total_cents = $2, charge_id = $3 WHERE id = $1", [
      input.orderId,
      input.priceCents,
      charge.id,
    ]);
    return { chargeId: charge.id };
  });
}
