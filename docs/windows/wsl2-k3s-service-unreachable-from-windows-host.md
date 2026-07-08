# Issue: K3s Services Unreachable from Windows Host Browser

**Status:** Resolved (workaround active — see permanent fix section)  
**Environment:** WSL2 (Ubuntu 22.04) + K3s + Istio Gateway API + Windows 11 with mirrored networking  
**Affected:** Any K3s NodePort or LoadBalancer service accessed from the Windows host browser

---

## Context

Running K3s inside WSL2 with `networkingMode=Mirrored` and `hostAddressLoopback=true` in `.wslconfig`. K3s is used to host services (e.g., `it-tools`) exposed via Istio Gateway API. Docker Compose (with Traefik on port 80) runs alongside K3s during migration.

**Symptom:** Services are reachable via `curl` from inside WSL2 but completely inaccessible from the Windows host browser — even with mirrored networking enabled, even via NodePort or LoadBalancer IP.

---

## Why This Happens

### The Three-Layer Problem

```
Windows Browser (localhost / 192.168.1.78)
        │
        │  Mirrored networking — treated as loopback
        ▼
WSL2 Loopback Interface (127.0.0.1)
        │
        │  Hits iptables OUTPUT chain
        ▼
K3s kube-proxy DNAT rules (only in PREROUTING)
        ✗  — traffic dropped / not redirected
```

K3s exposes services via **iptables DNAT rules** in the `PREROUTING` chain. This chain only intercepts traffic arriving on **external interfaces** (e.g., `eth1`). It does **not** intercept loopback traffic.

With WSL2 mirrored networking, traffic from the Windows browser to `localhost` or `192.168.1.78` (the machine's own LAN IP) is routed **through loopback** by both Windows and WSL2 — it never hits `PREROUTING`. It enters via the `OUTPUT` chain, where kube-proxy does not set up equivalent DNAT rules.

K3s's ServiceLB (Klipper) creates `svclb-*` pods that use the same iptables mechanism — they **do not** bind real TCP sockets to host ports. So `ss -tlnp` will show nothing for NodePort/LoadBalancer ports, confirming no real listener exists.

### Additional Complication: Port Conflicts with Docker Compose

Traefik (Docker Compose) binds to port 80 on the host. Istio's Gateway also defaults to port 80. Both fight for the same port. Changing the Gateway listener port is required when both coexist.

The annotation `k3s.io/nodeport` on the Gateway's `infrastructure.annotations` is **ignored** — Istio manages its own LoadBalancer service and does not defer to K3s ServiceLB for port binding decisions.

---

## Current Workaround

`kubectl port-forward` works because it runs a **real process with a real TCP socket** on the host. No iptables involved. It tunnels traffic via the Kubernetes API server to the target pod.

```bash
kubectl port-forward -n istio-system svc/istio-gateway-istio 30080:30080
```

Access via `http://localhost:30080/<service-path>` from Windows browser.

**Limitation:** Requires a running terminal session. Dies on disconnect. Not suitable for permanent access.

---

## Permanent Fix Options

### Option A — WSL2 `mirrored` + iptables loopback rule (Recommended for dev)

Add an iptables rule to redirect loopback traffic into the real routing path:

```bash
sudo iptables -t nat -I OUTPUT -d 127.0.0.1 -p tcp --dport 30080 -j DNAT --to-destination 192.168.1.78:30080
```

Make it persistent across reboots by adding to `/etc/rc.local` or a systemd unit that runs after K3s starts. Re-run whenever the gateway port changes.

### Option B — Deploy a host-network bridge pod (K8s-native)

Deploy an nginx or socat pod with `hostNetwork: true` that binds directly to a host port and proxies to the Istio Gateway ClusterIP. This creates a real socket listener that WSL2 can forward to Windows.

### Option C — Switch to a real Linux host (Production)

On a bare-metal or VM Linux host (not WSL2), this problem does not exist. NodePort and LoadBalancer services are fully accessible from any machine on the LAN. Migrate to a non-WSL2 environment for production use.

### Option D — Route through Traefik (During migration only)

Add a Traefik dynamic config to proxy specific paths or hostnames to K3s service ClusterIPs. Since Traefik is already accessible from Windows, this avoids the WSL2 networking issue entirely during the migration period.

---

## Troubleshooting Checklist (Next Time)

**Step 1 — Verify K8s is healthy (not a config problem)**
```bash
kubectl get all -n <namespace>
kubectl get httproute -n <namespace>    # should show Accepted + ResolvedRefs = True
kubectl get gateway -n istio-system     # should show Programmed = True
```

**Step 2 — Test from inside the cluster**
```bash
kubectl run test --rm -it --image=curlimages/curl -- curl http://<ClusterIP>:<port>/path
```
- Fails → problem is inside K8s (wrong port, broken selector, pod crash)
- Works → problem is host-to-cluster networking

**Step 3 — Check for real socket listeners on the host**
```bash
ss -tlnp | grep <port>
```
- Something listening → real path exists, check firewall
- **Nothing listening → iptables-only, will not work from WSL2 Windows host**

**Step 4 — Confirm the WSL2 loopback issue specifically**
```bash
curl -v --connect-timeout 3 http://127.0.0.1:<port>
```
- `Connection refused` → port not exposed on host at all
- **`Connection timed out` → iptables-only, loopback is being silently dropped**

**Step 5 — Confirm it's WSL2, not K8s, by testing from another device**

Try from a phone or another machine on the same LAN:
```
http://192.168.1.78:<nodeport>/path
```
- Works from phone, fails from Windows → **definitively a WSL2 loopback issue**, not K8s
- Fails from phone too → K8s iptables rules are broken, or a firewall is blocking

---

## Quick Reference

| Access Method | Works from Windows (WSL2)? | Reason |
|---|---|---|
| `kubectl port-forward` | ✅ Always | Real socket, no iptables |
| NodePort via `localhost` | ❌ | iptables only, loopback bypasses PREROUTING |
| LoadBalancer via own IP | ❌ | Own IP = loopback path in WSL2 mirrored mode |
| NodePort from another LAN device | ✅ | Arrives via eth1, PREROUTING applies |
| Through Traefik (Docker Compose) | ✅ | Traefik has a real socket on port 80 |
