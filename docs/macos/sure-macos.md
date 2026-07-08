# Issues with Sure on MacOS

## 1. Error with importing all data from old Sure instance

There's no proper way to fix this at the moment as there's no clear error log. The way I fixed it was to delete all data volumes and start from 0 again with the import.

## 2. Rules page failed to load

Running `docker compose logs sure-web` show this:

```bash
sure-web-1  | I, [2026-07-08T09:11:58.096830 #1]  INFO -- : {message: "Completed 404 Not Found in 0.397037ms", event: {http_response_sent: {body: nil, content_length: nil, headers_json: "{\"x-cascade\":\"pass\"}", request_id: "4b1dfb48-d20c-4efa-8f13-ca9ee210b602", service_name: nil, status: 404, duration_ms: 0.397037}}}
sure-web-1  | I, [2026-07-08T09:11:58.131613 #1]  INFO -- :   Rendered rules/index.html.erb within layouts/settings (23.9ms)
sure-web-1  | F, [2026-07-08T09:11:58.133291 #1] FATAL -- : ActionView::Template::Error (Unsupported action type: auto_categorize)
```

In the rules that we imported to this new Sure instance on MacOS, we haven't setup the OpenAI API key yet so it failed to load any rule with action type of `auto_categorize`. Thus, setting the API key in the setting will resolve this issue.