# Store notice from the app

The app's Settings → Store → **Store notice** edits the banner WooCommerce shows
across the top of the shop (the one under Appearance → Customize → WooCommerce →
Store Notice).

WooCommerce keeps that banner in two WordPress options,
`woocommerce_demo_store` (`yes`/`no`) and `woocommerce_demo_store_notice` (the
text), and does **not** expose them through its own REST settings API. They
left the General settings page for the Customizer in WooCommerce 3.3. WordPress
core's settings endpoint (`/wp-json/wp/v2/settings`) will carry any option that
is registered for REST, so the site needs this once:

```php
<?php
/**
 * Plugin Name: Store notice for the admin app
 * Description: Lets the Profound Aminos app read and set the WooCommerce store notice.
 */
add_action( 'rest_api_init', function () {
    register_setting( 'general', 'woocommerce_demo_store', [
        'type'         => 'string',
        'show_in_rest' => true,
        'default'      => 'no',
    ] );
    register_setting( 'general', 'woocommerce_demo_store_notice', [
        'type'         => 'string',
        'show_in_rest' => true,
        'default'      => '',
    ] );
} );
```

Install it as a must-use plugin (`wp-content/mu-plugins/store-notice-app.php`)
or paste it into the Code Snippets plugin. Nothing else changes: the Customizer
keeps working, and the app authenticates with the WordPress username and
application password it already holds for product photo uploads. That user
needs the `manage_options` capability, so an Administrator.

Until the snippet is in place, the app says the notice isn't available on this
store yet. To check from a computer:

```
curl -u 'USER:APP PASSWORD' https://profoundaminos.com/wp-json/wp/v2/settings
```

should list `woocommerce_demo_store` and `woocommerce_demo_store_notice` among
the keys.
