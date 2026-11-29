const priceCache = new Map<string, number>();

export async function getPriceCents(productId: string): Promise<number> {
  const cached = priceCache.get(productId);
  if (cached !== undefined) return cached;
  const res = await fetch(`/api/products/${encodeURIComponent(productId)}/price`);
  if (!res.ok) throw new Error(`price lookup failed: ${res.status}`);
  const { priceCents } = (await res.json()) as { priceCents: number };
  priceCache.set(productId, priceCents);
  return priceCents;
}

export async function submitCheckout(orderId: string, productId: string, cardToken: string): Promise<string> {
  const priceCents = await getPriceCents(productId);
  const res = await fetch("/api/checkout", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ orderId, cardToken, priceCents }),
  });
  if (!res.ok) throw new Error(`checkout failed: ${res.status}`);
  const { chargeId } = (await res.json()) as { chargeId: string };
  return chargeId;
}
