# Specs

What the app does, written as customer stories before any code. Each story has scenarios (acceptance criteria) in
Given / When / Then form, and the use cases below spell out the steps and every way they can fail. Under each
scenario, **Checked by** names the tests that prove it, as `File › Suite › Test`.

When behaviour changes, change the scenario first, then the test, then the code.

The money rules are in euros: the fake server and every example use EUR.

## 1. Find products

> As a customer planning my shopping,
> I want to search the shop as I type,
> so that I find what I need without browsing every aisle.

**Scenario: search online**
Given the customer has a connection
When they type a query
Then the app shows the products whose names contain every word of the query, ignoring case
And only the results for the last query typed appear, however fast they type

Checked by:
- `GroceryAPIContractTests › Grocery API contract › Search matches every word, ignoring case`
- `FeatureTests › Search › Searches only for the last query typed`

**Scenario: more results than fit one page**
Given a search has more results than one page
When the customer scrolls near the end of the list
Then the next page loads once, and nothing more loads after the last page
And the thumbnails of the next few rows start loading before they scroll into view

Checked by:
- `GroceryAPIContractTests › Grocery API contract › Search returns a page and a cursor, then the last page without one`
- `FeatureTests › Search › Loads the next page once, and stops at the last page`
- `FeatureTests › Search › Prefetches thumbnails for the rows just below, once each, at the row's pixel size`

**Scenario: nothing matches**
Given the customer has a connection
When they search for something the shop doesn't sell
Then the app says there are no results for that query

Checked by:
- `FeatureTests › Search › Says there are no results when nothing matches`

**Scenario: no connection**
Given the customer has no connection
When they search
Then the app says they're offline

Checked by:
- `FeatureTests › Search › Shows an offline message when the search fails offline`
- `AcceptanceTests › Acceptance › The cart is still there after relaunching with no connection` (the search half)

**Scenario: stock at a glance**
Given a search result is on offer, low in stock or sold out
Then its row shows a badge saying so

Checked by:
- `FeatureTests › Search › Row badges follow stock`
- `ProductRowSnapshotTests › Snapshots › Product rows: in stock, offer with a long name, sold out; light and dark`

## 2. See a product

> As a customer deciding what to buy,
> I want to see a product's price, offer and stock,
> so that I know what I'm getting before I add it.

**Scenario: load a product online**
Given the customer has a connection
When they open a product
Then the app shows its name, price, any offer price, and whether it's in stock

Checked by:
- `FeatureTests › Product detail › Shows the product after loading`
- `GroceryAPIContractTests › Grocery API contract › Loads a product with its offer price and stock`

**Scenario: a product seen before, now offline**
Given the customer opened the product earlier in this session
And they have no connection now
When they open it again
Then the app shows the copy it saw earlier

Checked by:
- `AcceptanceTests › Acceptance › The product screen still works offline for a product seen before`
- `DecoratorsTests › Caching and fallback › Falls back to the cached copy when offline`

**Scenario: a product never seen, offline**
Given the customer never opened the product
And they have no connection
When they open it
Then the app says it can't load the product, explaining that they're offline

Checked by:
- `DecoratorsTests › Caching and fallback › Keeps the network's error when the cache has nothing`
- `FeatureTests › Product detail › Shows a message when loading fails`

**Scenario: sold out**
Given the product is out of stock
Then the customer can't add it to the cart

Checked by:
- `FeatureTests › Product detail › Can't add to cart when sold out`

## 3. Keep a cart

> As a customer filling my basket over a few days,
> I want my cart to stay as I left it,
> so that I don't have to start again each time I open the app.

**Scenario: add a product**
Given the customer is signed in
When they add a product
Then it's in the cart, and the app confirms it
And adding the same product again increases its quantity instead of adding a second line

Checked by:
- `FeatureTests › Product detail › Adds to the cart and says so`
- `CartTests › Cart › Adding a product twice increases its quantity instead of adding a line`

**Scenario: quantity limits**
Given a product is already in the cart
When the customer goes past 20 of it, or down to zero
Then the cart stops at 20, and zero removes the line

Checked by:
- `CartTests › Cart › Stops at 20 of one product`
- `CartTests › Cart › Setting quantity to zero removes the line`
- `FeatureTests › Cart › Decrementing the last one removes the line`

**Scenario: relaunch with no connection**
Given the customer left items in the cart
When they relaunch the app with no connection
Then the cart still shows those items

Checked by:
- `AcceptanceTests › Acceptance › The cart is still there after relaunching with no connection`
- `FeatureTests › Cart › Restores the saved cart and saves every change`
- `StorageTests › CartStore contract` (every test, for the in-memory and file stores)

**Scenario: a cart saved by an older or newer app version**
Given the cart file was written by an older version of the app
When the app loads it
Then the cart is kept and saved in the current format
And a file written by a newer version is refused rather than misread

Checked by:
- `StorageTests › FileCartStore › Loads a version 1 file and writes it back as version 2`
- `StorageTests › FileCartStore › Refuses a file written by a newer app version`

**Scenario: recommendations**
Given the cart isn't empty
And recommendations are turned on
Then the cart suggests up to three products that aren't in it
And with recommendations turned off, the section doesn't appear

Checked by:
- `AcceptanceTests › Acceptance › Recommendations appear only when the flag is on`

## 4. Check out

> As a customer with a full cart,
> I want to choose a delivery slot and pay,
> so that my groceries arrive when I'm home.

**Scenario: choose a slot and a payment method**
Given the cart isn't empty
When the customer hasn't chosen a delivery slot and a payment method
Then they can't place the order

Checked by:
- `FeatureTests › Checkout › Needs a slot and a payment method before placing the order`
- `CheckoutTests › Placing an order › Rejects a missing delivery slot`
- `CheckoutTests › Placing an order › Rejects an empty cart without submitting`

**Scenario: the slots on offer**
Given the customer opens checkout
Then the app offers slots for 7 days, starting today, 4 a day, each with its own fee
And a slot can be chosen only if it isn't full, hasn't started, and isn't a same-day slot chosen after 14:00 store time

Checked by:
- `GroceryAPIContractTests › Grocery API contract › Delivery slots cover the next 7 days, 4 a day`
- `FeatureTests › Checkout › Same-day slots can't be chosen after 14:00 store time`
- `DeliverySlotPolicyTests › Delivery slot policy` (all three tests)

**Scenario: the total**
Given the customer has chosen a slot
Then the total is the items, minus any discount, plus the delivery fee
And standard delivery costs the slot's fee, and is free when the items come to more than €50
And express delivery costs €9.99, whatever the slot and the total
And the server charges the same delivery fee the customer saw
And the code `WELCOME10` takes 10% off items worth €20 or more, until it expires
And the server takes off the same discount, so the order and the order history show the price the customer saw

Checked by:
- `FeatureTests › Checkout › Totals include the slot fee and the discount`
- `FeatureTests › Checkout › Standard delivery is free over €50; express is always €9.99`
- `CheckoutTests › Delivery options` (both tests)
- `GroceryAPIContractTests › Grocery API contract › Charges the delivery fee checkout shows`
- `CheckoutTests › Applying a discount code` (all three tests)
- `FeatureTests › Checkout › Sends the applied code with the order`
- `GroceryAPIContractTests › Grocery API contract › Charges the discount checkout shows, and the total takes it off`

**Scenario: place the order**
Given the customer has chosen a slot and a payment method
When they place the order
Then the order is placed, the cart is emptied, and the confirmation shows
And pressing back from the confirmation doesn't return to checkout
And the order is first in their order history

Checked by:
- `AcceptanceTests › Acceptance › Placing an order empties the cart, shows the confirmation, and tops the history`
- `CompositionTests › Router › After placing an order, back doesn't return to checkout`
- `GroceryAPIContractTests › Grocery API contract › Placing an order reduces stock and appears in history`

**Scenario: something ran out while the customer was shopping**
Given a product in the cart sold out after it was added
When the customer places the order
Then the order isn't placed, and the app names the products that ran out

Checked by:
- `GroceryAPIContractTests › Grocery API contract › Ordering more than is in stock fails with the products that ran out`
- `FeatureTests › Checkout › Explains which items ran out`

**Scenario: the slot or the code stopped being valid**
Given the customer chose a slot or applied a code
And by the time they place the order the slot is full, has started or is past the same-day cutoff, or the server won't accept the code
When they place the order
Then the order isn't placed
And a refused slot is cleared so they choose another, with the slots reloaded
And a refused code is removed, so the total they see is the one they'll pay

Checked by:
- `GroceryAPIContractTests › Grocery API contract › Refuses a slot that's full, has started, or is same-day after 14:00`
- `GroceryAPIContractTests › Grocery API contract › Refuses a code it doesn't know, or one under its minimum spend`
- `FeatureTests › Checkout › A slot the server refuses is cleared, so the customer picks another`
- `FeatureTests › Checkout › A code the server refuses is removed, and the total no longer takes it off`

**Scenario: the same order sent twice**
Given the connection drops after the order was sent
When the app sends it again
Then the customer is charged for one order, not two

Checked by:
- `GroceryAPIContractTests › Grocery API contract › Sending the same order twice with one key places it once`
- `HTTPTests › Decorators › Retries a POST that has an idempotency key`
- `HTTPTests › Decorators › Never retries a POST without an idempotency key`

## 5. See and reorder past orders

> As a regular customer,
> I want to see my past orders and order one again,
> so that the weekly shop takes a minute.

**Scenario: history online**
Given the customer is signed in and has a connection
When they open their orders
Then the app shows their orders, newest first, and keeps a copy on the device

Checked by:
- `FeatureTests › Order history › Shows orders and saves them for offline use`
- `StorageTests › SwiftDataOrderStore › Returns the newest orders first, up to the limit`

**Scenario: history with no connection**
Given the customer has opened their orders before
When they open them with no connection
Then the app shows the saved orders and says it's showing them because the customer is offline

Checked by:
- `FeatureTests › Order history › Falls back to saved orders when offline`

**Scenario: saved orders first**
Given the customer has saved orders
When they open their orders
Then the saved orders appear at once, and are replaced when the network answers

Checked by:
- `FeatureTests › Order history › Shows saved orders at once, before the network answers`

**Scenario: reorder**
Given a past order
When the customer reorders it
Then every product still in stock is added at today's price, up to 20 of each
And the app names the products it couldn't add
And with no connection, the cart is left as it was

Checked by:
- `AcceptanceTests › Acceptance › Reordering adds what's in stock and says what isn't`
- `CheckoutTests › Reorder a past order` (all five tests)
- `FeatureTests › Order history › Says which items couldn't be reordered`

## 6. Follow a delivery

> As a customer waiting at home,
> I want to see where my order is,
> so that I know when to expect the driver.

**Scenario: live status**
Given the customer has just placed an order
And delivery tracking is turned on
Then the confirmation shows each status as it changes: being picked, out for delivery with an arrival time, delivered
And tracking stops once the order is delivered, or when the customer leaves the screen

Checked by:
- `ReliabilityTests › Live delivery tracking › Shows each status and stops once the order is delivered`
- `ReliabilityTests › Live delivery tracking › Leaving the screen stops tracking and releases the model`
- `CompositionTests › Delivery tracking adapter` (both tests)

**Scenario: delivery notifications**
Given the customer hasn't decided whether to allow notifications
When they open their orders
Then the app offers to turn on delivery updates
And once they've decided, the offer follows their choice

Checked by:
- `ReliabilityTests › Delivery updates permission` (both tests)

## 7. Sign in and out

> As someone who shares a phone,
> I want signing out to clear my cart and orders,
> so that the next person starts clean.

**Scenario: screens that need a customer**
Given nobody is signed in
Then the shop, cart, checkout and orders aren't available until someone signs in

Checked by:
- `CompositionTests › Composition root › Customer screens need a signed-in customer`

**Scenario: sign out**
Given a customer is signed in, with items in the cart
When they sign out
Then their cart and token are released, and navigation goes back to the start
And the next customer gets their own cart file and their own saved orders
And each checkout starts fresh, with nothing chosen in an earlier one

Checked by:
- `CompositionTests › Composition root › Signing out releases the customer's cart and resets navigation`
- `CompositionTests › Composition root › Each checkout gets a new session`
- `StorageTests › SwiftDataOrderStore › Each customer's file keeps their own orders`

**Scenario: come back later**
Given a customer signed in and closed the app
When they open it again
Then they're still signed in, until they sign out

Checked by:
- `CompositionTests › Composition root › A signed-in customer is still signed in after relaunching, until they sign out` (in `swift test` on macOS: the iOS simulator gives tests no Keychain)

## 8. Open a link

> As a customer tapping a link in an email,
> I want the app to open on the product or order it's about,
> so that I don't have to find it myself.

**Scenario: a link the app knows**
Given a `grocery://` link or an `https://example.com` link to a product, the cart or an order
When the customer opens it
Then the app shows that screen, and a product link replaces whatever was open in the shop

Checked by:
- `CompositionTests › Deep links › Links map to routes`
- `CompositionTests › Router › A product link replaces whatever was open in the shop`

**Scenario: a link the app doesn't know**
Given a malformed link, or one for another site
When the customer opens it
Then the app stays where it is

Checked by:
- `CompositionTests › Deep links › Malformed or foreign links map to nothing`
- `CompositionTests › Router › Unknown links are ignored`

## Use cases

The steps behind the stories, with each way a step can fail. Error messages are the ones the customer sees.

### Search products

Data: the query, and the cursor of the page already shown (none for the first page).

Happy path:
1. Wait until the customer stops typing for 300 ms. Drop any search for an older query.
2. Request the page for the query and cursor.
3. Turn each product in the response into a row. Drop any product the app can't read; keep the rest.
4. Show the rows. Keep the next cursor, if there is one, for the next page.

Sad paths:
- No connection: "You're offline."
- The request times out: "This is taking longer than usual."
- Any other failure: "Couldn't load products. Try again in a moment."
- No products match: an empty state that names the query.
- Loading a later page fails: keep the rows already shown; scrolling again retries that page.

### Load a product

Data: the product ID.

Happy path:
1. Request the product.
2. Keep a copy on the device.
3. Show it.

Sad paths:
- The request fails, and a copy was kept earlier: show the copy.
- The request fails, and there's no copy: show the request's error.
- The product doesn't exist: not found.
- The customer left the screen: stop, and don't read the copy for nobody.

### Save the cart

Data: the cart.

Happy path:
1. After every change, write the whole cart, with its format version, to the customer's own cart file.

Sad paths:
- The file is from an older format: read it and write it back in the current one.
- The file is from a newer format: refuse it, rather than lose what the newer app wrote.
- The file is corrupt: the store reports it, and the cart screen starts empty.

### Place an order

Data: the cart, the chosen delivery slot, standard or express, the applied discount code, the payment method, an idempotency key made once per checkout.

Happy path:
1. Check the cart isn't empty and a slot is chosen.
2. Send the order, with standard or express, the discount code, the customer's token and the idempotency key.
   The server checks the slot and the code again, and charges the same delivery fee and discount.
3. Empty the cart, track the order in analytics, and show the confirmation.

Sad paths:
- Empty cart or no slot: don't send anything.
- Products ran out: "Not enough in stock: …. Update your cart and try again." Keep the cart.
- The server is unavailable (503): retry with backoff, with the same key, so the order is placed once.
- The slot is no longer bookable: "That delivery slot is no longer available. Choose another one." Clear the slot and reload the slots.
- The server refuses the code: "That code can't be used on this order, so it was removed. Check the total and try again."
- Any other failure: "Couldn't place your order. Nothing was charged; try again." Keep the cart.

### Load order history

Data: the page cursor.

Happy path:
1. Show the saved orders at once, if there are any.
2. Request the orders.
3. Show them, newest first, and save them on the device.

Sad paths:
- No connection, with saved orders: keep showing them, and say why.
- No connection, nothing saved: show the error, with a way to try again.
- An order has a status the app doesn't know: show it as it is, rather than fail the whole page.

### Reorder a past order

Data: the past order's lines.

Happy path:
1. Request today's price and stock for each product.
2. Add each product that's in stock, at today's price, up to 20 of each.
3. Name the products that were skipped or reduced.

Sad paths:
- Every product is out of stock: add nothing, and say so.
- The catalogue can't be reached: leave the cart as it was.

## Found while writing these specs

Fixed:

- The server waived the delivery fee over €50 but checkout still showed it. Both now use the rule above.
- Standard and express delivery were defined but never offered. Checkout now offers both, and sends the choice.
- The same-day cutoff was defined but never applied. The server now offers today's slots, and checkout applies it.
- Saved orders were shared by everyone on the device. Each customer now has their own file.
- The discount wasn't sent with the order, so the server and order history showed the full price. The server now applies it.
- The server accepted any slot. It now refuses one that's full, has started, or is same-day after 14:00.
