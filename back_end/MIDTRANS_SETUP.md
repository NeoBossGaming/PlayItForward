# Midtrans setup (Core API, QRIS via GoPay)

The backend charges QRIS with the Midtrans **Core API** and the **server key**.
(BI-SNAP was tried first, but a sandbox account must be enabled by Midtrans to
generate BI-SNAP credentials; it may be revisited later.)

Put this in `back_end/functions/.env` (git-ignored, never commit it):

```
MIDTRANS_SERVER_KEY=SB-Mid-server-...
MIDTRANS_IS_PRODUCTION=false
# Only to make the local emulator call the real sandbox (default: placeholder QR)
# MIDTRANS_USE_IN_EMULATOR=true
```

## How it works
- `createOrder` calls `POST /v2/charge` (`payment_type: qris`, acquirer gopay),
  with our order id as Midtrans's `order_id`, and returns `qr` (the QRIS string)
  and `qr_image` (base64 PNG fetched from Midtrans).
- Midtrans calls `midtransNotify` when the status changes. The function checks
  `signature_key` (SHA-512 of order_id + status_code + gross_amount + server
  key), that the status is `settlement` and that the amount matches, then marks
  the order paid and records the payment in one transaction.
- The emulator uses a placeholder QR and `markPaid` unless
  `MIDTRANS_USE_IN_EMULATOR=true`. A deployed backend with no server key answers
  `503 PAYMENT NOT CONFIGURED`.

## Steps
1. Deploy the functions (`firebase deploy --only functions`) and copy the
   `midtransNotify` URL.
2. Midtrans Dashboard (Sandbox) > Settings > Configuration > **Payment
   Notification URL**: paste it, Save.
3. Create an order, then open `https://simulator.sandbox.midtrans.com/v2/qris/index` (accounts made before 4 Nov 2024 use `/qris/index`),
   paste the QR URL or scan the image, and pay. The order turns `paid`.
