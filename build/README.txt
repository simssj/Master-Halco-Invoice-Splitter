INVOICE SPLITTER

Build (one time):
  1. Open Terminal and run:  xcode-select --install   (skip if already installed)
  2. cd into this folder and run:  bash build.sh
  3. Drag "Master Halco Invoice Splitter.app" into Applications.
  4. First launch only: right-click the app > Open.

Use:
  Drag a PDF onto the app window or its Dock icon. A folder named
  "<your file> - invoices" appears next to the original PDF, containing
  one PDF per invoice (named Invoice_<number>.pdf).

How it splits:
  Each "Page 1 of N" starts a new invoice; the invoice number is read from the
  "INVOICE <9 digits>" text. Anything unexpected (page count mismatch, missing
  number) is listed in the app window.
