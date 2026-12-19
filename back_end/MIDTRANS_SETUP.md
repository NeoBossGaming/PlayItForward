# Midtrans BI-SNAP (QRIS) setup

The backend uses the **BI-SNAP Core API** (not the older server-key Core API),
so the old `MIDTRANS_SERVER_KEY` is **not used**. BI-SNAP needs the values below.
Put them in `back_end/functions/.env` (git-ignored, never commit):

```
MIDTRANS_IS_PRODUCTION=false
MIDTRANS_CLIENT_ID=...          # from Midtrans credential exchange
MIDTRANS_CLIENT_SECRET=...      # same
MIDTRANS_PARTNER_ID=...         # optional, defaults to the client id
MIDTRANS_CHANNEL_ID=...         # 5 digits, from Midtrans
MIDTRANS_MERCHANT_ID=...        # optional, your MID
MIDTRANS_PRIVATE_KEY_PATH=/ABSOLUTE/path/to/PlayItForward/back_end/keys/our_private.pem  # or MIDTRANS_PRIVATE_KEY="-----BEGIN...\n..."
MIDTRANS_PUBLIC_KEY_PATH=/ABSOLUTE/path/to/PlayItForward/back_end/keys/midtrans_public.pem # or MIDTRANS_PUBLIC_KEY
```

1. Make a `back_end/keys/` folder (git-ignored) and keep every key file there. Make our key pair: `openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out our_private.pem`
   then `openssl rsa -in our_private.pem -pubout -out our_public.pem`.
2. Dashboard (Sandbox) > Settings > Access Keys > Payment BI SNAP > Start generate
   credential: paste `our_public.pem`. Midtrans gives the client id, client
   secret, partner id and channel id, and **Midtrans's public key**.
   (If the BI SNAP menu is missing, ask support@midtrans.com to enable it.)
3. Deploy, then set Dashboard > Settings > Payments > BI Snap Notification URL
   to the `midtransNotify` function URL. Midtrans calls
   `<URL>/v1.0/qr/qr-mpm-notify`; the function accepts any sub-path.
   Midtrans may require its IP ranges to be allowed.
4. Test: create an order, open `https://simulator.sandbox.midtrans.com/openapi/qris/index`,
   paste the `qr_image`/QR URL, scan, pay. The order turns `paid`.

Without these values the emulator still works (placeholder QR + `markPaid`);
a deployed backend answers `503 PAYMENT NOT CONFIGURED`.
