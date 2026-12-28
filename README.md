<p align="center">
  <img src="assets/logo-rb.webp" alt="k8c.rb logo" width="480">
</p>

# k8c.rb

Kubernetes client and `k8c-kubectl` CLI. Requires Ruby 3.2+ (stdlib only, zero runtime gem dependencies).

Version 0.1.0 follows [client-go at cd977426cd2c](https://github.com/kubernetes/client-go/commit/cd977426cd2cf215e1437a2976dbba3e62e8ed29).

## Install

```sh
gem install k8c -v 0.1.0
```

## List pods

Reads `./kubeconfig` and prints up to 10 pod names in `default` (pass an empty path for in-cluster config or default `KUBECONFIG` / `~/.kube/config` rules):

```ruby
require "k8c/typed"

def object_or_raise(result)
  raise result.dig("error", "message") if result["error"]
  result.fetch("object")
end

config = K8C.build_config_from_flags("", "./kubeconfig", {}, K8C::OSFileSystem.new)
client = K8C::Client.new(config)
api = K8C::Clientset.new(client)
pods = api.core_v1.pods("default")
list = object_or_raise(pods.list(K8C::MetaV1ListOptions.new(limit: 10)))

Array(list.items).each do |item|
  pod = K8C::CoreV1Pod.new(item)
  puts K8C::MetaV1ObjectMeta.new(pod.metadata).name
end
```

Run with `ruby pods.rb`.

## Examples

The examples below reuse the variables and `object_or_raise` helper from [List pods](#list-pods).
Typed calls return a hash with `"code"`, `"object"`, `"error"`, `"body"` and `"warnings"`. The helper returns the model in `result["object"]` or raises on a Kubernetes error. Local failures raise exceptions.

Models inherit from `K8C::APIObject`, a string-keyed hash with named accessors. The list above is a `K8C::CoreV1PodList`. Its items and their metadata are plain hashes, so wrap them in `K8C::CoreV1Pod` and `K8C::MetaV1ObjectMeta` to use those accessors.

### Create a ConfigMap (server dry run)

`K8C::CoreV1ConfigMap.new` leaves `kind` and `api_version` unset. The typed client adds `ConfigMap` and `v1` to the create request. This dry run asks the API server to validate the ConfigMap without saving it.

```ruby
cm = K8C::CoreV1ConfigMap.new
cm.metadata = K8C::MetaV1ObjectMeta.new(name: "app-config", namespace: "default")
cm.data = { "mode" => "prod" }

options = K8C::MetaV1CreateOptions.new
options.dry_run = ["All"]
maps = api.core_v1.config_maps(cm.metadata.namespace)
preview = object_or_raise(maps.create(cm, options))
puts preview.data.fetch("mode")
```

### Server-side apply

This creates or updates `app-config` in the `default` namespace.

```ruby
cm = K8C.new_apply_core_v1_config_map("app-config", "default")
cm.data = { "mode" => "prod" }

options = K8C::MetaV1ApplyOptions.new
options.field_manager = "my-controller"
maps = api.core_v1.config_maps("default")
saved = object_or_raise(maps.apply(cm, options))
puts saved.data.fetch("mode")
```

`K8C.new_apply_core_v1_config_map` builds a `K8C::ApplyCoreV1ConfigMap` with the kind, API version, name and namespace set. The client decodes the response into a `K8C::CoreV1ConfigMap`.

### Watch pods

Stream pod events with automatic reconnect and bookmark recovery:

```ruby
options = K8C::MetaV1ListOptions.new
options.resource_version = K8C::MetaV1ListMeta.new(list.metadata).resource_version
pods.watch(options, retry_watch: true).each do |event|
  type, object = event.values_at("type", "object")
  raise K8C::MetaV1Status.new(object).message if type == "ERROR"

  pod = K8C::CoreV1Pod.new(object)
  metadata = K8C::MetaV1ObjectMeta.new(pod.metadata)
  puts "#{type} #{metadata.name}"
end
```

### Discovery and dynamic resources

Resolve any API kind or CRD at runtime and read paged lists:

```ruby
kind = K8C::MetaV1GroupVersionKind.new(group: "apps", kind: "Deployment")
mapping = K8C.rest_mapping(api.discover, kind)
page = api.resource(mapping, "default").list_pages("page-size" => 100)
raise page.dig("error", "message") if page["error"]

page.fetch("items").each do |item|
  deployment = K8C::AppsV1Deployment.decode(item)
  puts K8C::MetaV1ObjectMeta.new(deployment.metadata).name
end
```

### Raw REST requests

Pass ordered `rest.Request` builder calls for endpoints outside the typed clients:

```ruby
version = client.request([["absolute", "/version"]])
```

### Offline kubeconfig

Parse, minify, redact, and serialize kubeconfigs without a cluster:

```ruby
require "k8c"

cfg = K8C.kubeconfig_parse(File.read("./kubeconfig"))
yaml_text = K8C.kubeconfig_write(K8C.kubeconfig_redact(K8C.kubeconfig_minify(cfg)))
```

## kubectl

Call `K8C.run_kubectl` or run the gem's `k8c-kubectl` executable. Follows [kubectl at 30b3ecddc9bb](https://github.com/kubernetes/kubectl/commit/30b3ecddc9bbf43edf608ffc9c247da875278712). Run `k8c-kubectl help` to list commands and `k8c-kubectl COMMAND --help` for options.

```sh
# Offline manifests and kustomize
k8c-kubectl version --client
k8c-kubectl create deploy demo --image=web:1 --dry-run=client -oyaml
k8c-kubectl kustomize ./overlay

# Query, watch, and wait
k8c-kubectl api-resources -owide
k8c-kubectl get pods -A --sort-by=.metadata.name
k8c-kubectl wait --for=condition=Ready pod/web --timeout=30s

# Remote exec and TCP port forwarding (localhost by default)
k8c-kubectl exec pod/web -- date
k8c-kubectl port-forward pod/web 8080:80
k8c-kubectl port-forward service/web :http

# Verbose HTTP tracing (stderr) and profiling
k8c-kubectl get pods --watch -v=6 --log-flush-frequency=1s
k8c-kubectl get pods -v=9
k8c-kubectl get pods --profile=cpu --profile-output=/tmp/cpu.pprof

# Shell completion (registers `kubectl`) and plugins
k8c-kubectl completion bash
k8c-kubectl plugin list
```

- `exec`, `attach`, `cp`, and interactive `run`/`debug` require WebSocket v5 (`cp` needs `tar` in the container).
- `port-forward` negotiates SPDY over WebSocket with direct SPDY fallback via the bundled [spdy.dev 0.1.0 runtime](https://github.com/wallyqs/spdy.dev/commit/e12fe4db9531c2b273495e08479ae0a43dd2ed6d).
- `-v=9` logs masked headers, a curl command, and timings without payloads; review logs before sharing.
- `proxy` and `port-forward` expose your credentials to callers; keep listeners on localhost or a private Unix socket.
- Plugins, completions, `edit`, and `diff` run programs from `PATH`; use a trusted `PATH` and preview mutations with `--dry-run=client` or `--dry-run=server`.

## Features

- **Typed API**: 164 resources across 23 API groups (56 group versions), 2190 generated models, and 148 server-side apply builders
- **Config & auth**: YAML 1.1 kubeconfig load/merge/validate/minify/flatten/redact, in-cluster config, rotating token files, mTLS, impersonation, and cached exec plugins
- **REST transport**: TLS/mTLS, same-server redirects, warning headers, Kubernetes `Status` errors, throttling, and retries
- **Dynamic & discovery**: unstructured clients, API discovery, REST mapping, paged lists, and conflict retries
- **Watches & informers**: streaming responses, bookmark recovery, shared informers with per-handler resync, filtered events, and local listers
- **Controllers**: typed work queues with per-key rate limiting, Lease-based leader election, LeaseCandidate publication and renewal (`coordination.k8s.io/v1beta1`)

## Public functions

Call these functions as module methods on `K8C`, for example `K8C.build_config_from_flags`.

<details>
<summary>All 122 public functions</summary>

- **Kubeconfig**: `kubeconfig_decode`, `kubeconfig_parse`, `kubeconfig_encode`, `kubeconfig_write`, `kubeconfig_write_to_file`, `kubeconfig_resolve_paths`, `kubeconfig_relativize_paths`, `kubeconfig_minify`, `kubeconfig_shorten`, `kubeconfig_redact`, `kubeconfig_flatten`, `kubeconfig_load`, `kubeconfig_default_filename`, `kubeconfig_loading_rules`
- **Config validation**: `is_config_empty`, `kubeconfig_validate`, `kubeconfig_confirm_usable`
- **REST config and overrides**: `parse_timeout`, `rest_config`, `client_namespace`, `merged_raw_config`
- **Authentication and exec plugins**: `validate_plugin_policy`, `exec_credential_request`, `exec_credential_decode`, `exec_credential_expired`, `exec_credential_error`, `auth_headers`, `load_exec_credential`, `load_exec_credential_from_env`
- **Clientcmd and in-cluster config**: `in_cluster_config`, `is_empty_config_error`, `is_context_not_found`, `is_configuration_invalid`, `empty_config_error`, `missing_config_message`, `deferred_raw_config`, `deferred_client_config`, `deferred_namespace`, `build_config_from_flags`, `build_config_from_getter`, `default_path_options`, `path_options_view`, `loading_rules_starting_config`, `path_options_starting_config`, `remove_namespaces_prefix`, `auth_info_load`, `auth_info_complete`, `auth_info_merge_config`, `modify_config`, `new_kubeconfig_part`
- **REST requests**: `path_segment_errors`, `default_versioned_api_path`, `default_server_url`, `server_url_for`, `kubernetes_user_agent`, `rest_request`
- **Responses, warnings and retries**: `rest_retry`, `rest_warnings`, `rest_result`
- **Client transport and state**: `copy_client_config`, `load_tls_files`, `client_tls`, `cached_file_token`, `url_backoff`, `client_headers`, `redirect_chain`, `client_do`, `client_raw`, `client_stream`, `client_throttle`, `rest_client_info`
- **Kubernetes API objects and apply**: `api_object`, `apply_configuration`, `apply_fields`, `api_time`, `api_quantity`
- **Typed request execution**: `event_selector`, `typed_request`, `typed_do`
- **Dynamic resources, paging and conflict retry**: `dynamic_request`, `dynamic_do`, `dynamic_pages`, `conflict_defaults`, `retry_on_conflict`
- **API discovery and REST mapping**: `discovery_media`, `split_discovery`, `preferred_resources`, `rest_mapping`, `discovery_request`, `discovery_get`, `discover`
- **Streaming watches and bookmark recovery**: `watch_events`, `watch_stream`
- **Informer stores, indexes and listers**: `cache_key`, `split_cache_key`, `cache_store`, `filter_events`, `informer_update`, `informer_schedule`
- **Reflector list/watch snapshots**: `reflector_read`
- **Rate-limited work queues**: `queue_limiter`, `work_queue`
- **Leader election and Lease records**: `lease_lock`, `lease_record`, `lease_spec`, `leader_config`, `leader_election`
- **Coordinated LeaseCandidate publication**: `candidate_config`, `candidate_controller`
- **YAML**: `yaml_parse`, `yaml_text`
- **URLs**: `url_resolve`, `url_parse`
- **Paths**: `path_clean`, `path_dir`, `path_join`, `path_rel`, `path_resolve`, `path_make_abs`
- **kubectl argument parsing**: `kubectl_parse`
- **kubectl**: `kubectl_run`, `kubectl_run_client`

</details>

## Acknowledgements

k8c's behavior is derived from [client-go](https://github.com/kubernetes/client-go) and [kubectl](https://github.com/kubernetes/kubectl), the work of the Kubernetes Authors and community. See `NOTICE` and `LICENSES/` for the full notices.

k8c is an independent project and is not affiliated with or endorsed by the Kubernetes project.
