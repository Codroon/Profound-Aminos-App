# Address update: WooCommerce and PluginHive in one call

Second WPCode snippet, named `PA PluginHive address update`, Run Everywhere.
It depends on the helpers in `PA PluginHive lookup (read-only)` (`pa_ph_call`,
`pa_ph_find_order`), so that snippet must stay active.

Endpoint: `POST /wp-json/pa/v1/pluginhive/order/{id}/address`, same
permission as the lookup (`manage_woocommerce`, the app's WordPress
application password).

Body, WooCommerce field names, either or both blocks:

```json
{
  "shipping": {"first_name": "...", "last_name": "...", "company": "", "address_1": "...",
               "address_2": "...", "city": "...", "state": "MN", "postcode": "55408",
               "country": "US", "phone": "..."},
  "billing":  {"...": "...", "email": "..."},
  "note": "Megan, from the app"
}
```

What it does, in order:

1. Saves the address on the WooCommerce order and adds an order note saying
   who changed it.
2. Looks the order up in PluginHive. Not found (order never reached
   processing): stops here, `pluginhive.found` false.
3. Found, no label: sends the same address to PluginHive's `updateaddress`,
   then reads the order back so the response shows the address PluginHive
   now holds (it may have corrected it).
4. Found, label already created: WooCommerce only, and
   `pluginhive.labelInTheWay` true, so the app can say the label must be voided
   and recreated. Sending `"with_label": true` in the body overrides that and
   pushes the address anyway. That branch is for the next step, once the void
   and recreate calls are captured.

A PluginHive failure after the WooCommerce save still returns HTTP 200 with
`ok` true and `pluginhive.error` set, so the app can say "saved in
WooCommerce, PluginHive refused" instead of pretending nothing happened.

```php
<?php
add_action('rest_api_init', function () {
    register_rest_route('pa/v1', '/pluginhive/order/(?P<id>\d+)/address', [
        'methods'             => 'POST',
        'permission_callback' => function () { return current_user_can('manage_woocommerce'); },
        'callback'            => 'pa_ph_update_address',
    ]);
});

/** Keys WooCommerce accepts on an address. Anything else in the request is dropped. */
function pa_ph_clean_address(array $in, $type) {
    $keys = ['first_name', 'last_name', 'company', 'address_1', 'address_2', 'city', 'state', 'postcode', 'country', 'phone'];
    if ($type === 'billing') $keys[] = 'email';
    $out = [];
    foreach ($keys as $k) {
        if (array_key_exists($k, $in)) $out[$k] = sanitize_text_field((string) $in[$k]);
    }
    return $out;
}

/** The shape PluginHive's updateaddress wants, from a WooCommerce address. */
function pa_ph_address_data(array $a, $email) {
    $country = strtoupper($a['country'] ?? '');
    $state   = strtoupper($a['state'] ?? '');
    return [
        'firstName'           => $a['first_name'] ?? '',
        'lastName'            => $a['last_name'] ?? '',
        'companyName'         => $a['company'] ?? '',
        'addressLine1'        => $a['address_1'] ?? '',
        'addressLine2'        => $a['address_2'] ?? '',
        'email'               => $email,
        'city'                => $a['city'] ?? '',
        'stateCode'           => $state,
        'postalCode'          => $a['postcode'] ?? '',
        'country'             => $country,
        'phone'               => $a['phone'] ?? '',
        'taxId'               => '',
        'countryAndStateCode' => $country . ':' . $state,
    ];
}

function pa_ph_update_address(WP_REST_Request $req) {
    $id = (int) $req['id'];
    $wc = wc_get_order($id);
    if (!$wc) return new WP_Error('not_found', 'WooCommerce order not found', ['status' => 404]);

    $body     = $req->get_json_params() ?: [];
    $shipping = isset($body['shipping']) && is_array($body['shipping']) ? pa_ph_clean_address($body['shipping'], 'shipping') : null;
    $billing  = isset($body['billing'])  && is_array($body['billing'])  ? pa_ph_clean_address($body['billing'], 'billing')   : null;
    if (!$shipping && !$billing) {
        return new WP_Error('bad_request', 'Send a shipping or billing address', ['status' => 400]);
    }
    $who = sanitize_text_field((string) ($body['note'] ?? 'the app'));

    // 1. WooCommerce first. If this fails nothing else happens.
    if ($shipping) $wc->set_address($shipping, 'shipping');
    if ($billing)  $wc->set_address($billing, 'billing');
    $wc->save();
    $wc->add_order_note(sprintf('%s address updated by %s.', $shipping && $billing ? 'Billing and shipping' : ($shipping ? 'Shipping' : 'Billing'), $who));

    $out = [
        'ok'   => true,
        'woo'  => ['id' => $id, 'number' => $wc->get_order_number(), 'status' => $wc->get_status(),
                   'shipping' => $wc->get_address('shipping'), 'billing' => $wc->get_address('billing')],
    ];

    // 2. Is PluginHive holding a copy?
    $ph = pa_ph_find_order($wc->get_order_number());
    if (is_wp_error($ph)) {
        $out['pluginhive'] = ['found' => null, 'updated' => false, 'error' => $ph->get_error_message()];
        return $out;
    }
    if (!$ph) {
        $out['pluginhive'] = ['found' => false, 'updated' => false];
        return $out;
    }
    $hasLabel = !empty($ph['currentLabelSummaryUUID']);
    $out['pluginhive'] = [
        'found'          => true,
        'subOrderUUID'   => $ph['subOrderUUID'] ?? null,
        'status'         => $ph['storePepStatus'] ?? null,
        'hasLabel'       => $hasLabel,
        'labelInTheWay'  => false,
        'updated'        => false,
    ];

    // 4. A label already carries the old address. Leave PluginHive alone unless told otherwise.
    if ($hasLabel && empty($body['with_label'])) {
        $out['pluginhive']['labelInTheWay'] = true;
        return $out;
    }

    // 3. Push each changed address to PluginHive.
    $email = $wc->get_billing_email();
    foreach (['shipping' => $shipping, 'billing' => $billing] as $type => $addr) {
        if (!$addr) continue;
        $full = $wc->get_address($type); // the saved, complete address, not only the fields sent
        $res  = pa_ph_call('PUT', pa_ph_api_base() . '/api/orders/updateaddress', [
            'addressData'  => pa_ph_address_data($full, $email),
            'subOrderUUID' => $ph['subOrderUUID'],
            'storeUUID'    => $ph['storeUUID'],
            'addressType'  => $type,
            'isBulkAction' => false,
        ]);
        if (is_wp_error($res)) {
            $out['pluginhive']['error'] = $type . ': ' . $res->get_error_message();
            $out['pluginhive']['detail'] = $res->get_error_data();
            $wc->add_order_note('PluginHive did not take the ' . $type . ' address: ' . $res->get_error_message());
            return $out;
        }
        if (empty($res['success'])) {
            $out['pluginhive']['error'] = $type . ': PluginHive answered without success';
            $out['pluginhive']['detail'] = $res;
            return $out;
        }
    }
    $out['pluginhive']['updated'] = true;
    $wc->add_order_note('PluginHive address updated to match.');

    // What PluginHive holds now, after any correction it applied.
    $after = pa_ph_find_order($wc->get_order_number());
    if (!is_wp_error($after) && $after) {
        $out['pluginhive']['shipping'] = $after['shipping'] ?? null;
        $out['pluginhive']['billing']  = $after['billing'] ?? null;
    }
    return $out;
}
```

## Test on the processing order (315403), address line 2 only

```
curl.exe -s -u "mujtaba.abbas" -X POST -H "Content-Type: application/json" ^
  -d "{\"shipping\":{\"address_2\":\"Unit 7\"},\"note\":\"Rehan, curl test\"}" ^
  https://profoundaminos.com/wp-json/pa/v1/pluginhive/order/315403/address
```

Expected: `woo.shipping.address_2` is "Unit 7", `pluginhive.found` true,
`pluginhive.updated` true, and `pluginhive.shipping.address_2` "Unit 7" (or
PluginHive's corrected form of it). Check the PluginHive dashboard shows the
same, then run it again with `"address_2":""` to put it back.

Then the same on 315410: `pluginhive.found` false, WooCommerce updated only.
