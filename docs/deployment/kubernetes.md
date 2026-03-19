# Kubernetes Deployment

## Overview

The SSE Proxy System can be deployed on Kubernetes for scalable, resilient operation. This guide covers deployment configurations, resource requirements, and best practices.

## Deployment YAML

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: sse-proxy
  labels:
    app: sse-proxy
spec:
  replicas: 10
  selector:
    matchLabels:
      app: sse-proxy
  template:
    metadata:
      labels:
        app: sse-proxy
    spec:
      containers:
      - name: sse-proxy
        image: sse-proxy:latest
        env:
        - name: PROXY_ID
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        - name: NNG_PEERS
          value: "sse-proxy-0.sse-proxy:5555,sse-proxy-1.sse-proxy:5555"
        resources:
          requests:
            memory: "4Gi"
            cpu: "2"
          limits:
            memory: "8Gi" 
            cpu: "4"
        ports:
        - containerPort: 8080  # HTTP/SSE
          name: http
        - containerPort: 5555  # NNG mesh
          name: nng
        - containerPort: 9090  # Metrics
          name: metrics
        readinessProbe:
          httpGet:
            path: /health
            port: 9090
          initialDelaySeconds: 5
          periodSeconds: 10
        livenessProbe:
          httpGet:
            path: /health
            port: 9090
          initialDelaySeconds: 30
          periodSeconds: 30
---
apiVersion: v1
kind: Service
metadata:
  name: sse-proxy
  labels:
    app: sse-proxy
spec:
  ports:
  - port: 8080
    targetPort: 8080
    name: http
  - port: 5555
    targetPort: 5555
    name: nng
  - port: 9090
    targetPort: 9090
    name: metrics
  clusterIP: None
  selector:
    app: sse-proxy
```

## Headless Service

The deployment uses a headless service (`clusterIP: None`) to enable direct peer-to-peer communication between proxy instances. This is essential for the NNG mesh topology.

## StatefulSet vs Deployment

For production deployments, consider using a StatefulSet instead of a Deployment:

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: sse-proxy
spec:
  serviceName: "sse-proxy"
  replicas: 10
  selector:
    matchLabels:
      app: sse-proxy
  template:
    metadata:
      labels:
        app: sse-proxy
    spec:
      containers:
      - name: sse-proxy
        image: sse-proxy:latest
        env:
        - name: PROXY_ID
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        # ... rest of configuration
  volumeClaimTemplates:
  - metadata:
      name: data
    spec:
      accessModes: [ "ReadWriteOnce" ]
      resources:
        requests:
          storage: 10Gi
```

## Resource Requirements

### Per Pod Resources

```yaml
resources:
  requests:
    memory: "4Gi"
    cpu: "2"
  limits:
    memory: "8Gi" 
    cpu: "4"
```

### Scaling Considerations

- **Memory**: Each proxy can handle ~1M connections with 8GB RAM
- **CPU**: More cores improve connection handling and message processing
- **Network**: High bandwidth requirements for message distribution

## Environment Configuration

### Proxy Identification

```yaml
env:
- name: PROXY_ID
  valueFrom:
    fieldRef:
      fieldPath: metadata.name
```

Each pod gets a unique identifier based on its name.

### Peer Discovery

```yaml
- name: NNG_PEERS
  value: "sse-proxy-0.sse-proxy:5555,sse-proxy-1.sse-proxy:5555"
```

Peers can be specified explicitly or discovered through service DNS.

## Health Checks

### Readiness Probe

```yaml
readinessProbe:
  httpGet:
    path: /health
    port: 9090
  initialDelaySeconds: 5
  periodSeconds: 10
```

Ensures the proxy is ready to handle connections before receiving traffic.

### Liveness Probe

```yaml
livenessProbe:
  httpGet:
    path: /health
    port: 9090
  initialDelaySeconds: 30
  periodSeconds: 30
```

Detects unresponsive proxies and triggers restarts.

## Network Policies

Implement network policies to secure communication:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: sse-proxy-policy
spec:
  podSelector:
    matchLabels:
      app: sse-proxy
  policyTypes:
  - Ingress
  - Egress
  ingress:
  - from:
    - podSelector:
        matchLabels:
          app: sse-proxy
    ports:
    - protocol: TCP
      port: 5555
  - from:
    - namespaceSelector:
        matchLabels:
          name: client-apps
    ports:
    - protocol: TCP
      port: 8080
  egress:
  - to:
    - podSelector:
        matchLabels:
          app: sse-proxy
    ports:
    - protocol: TCP
      port: 5555
  - to:
    - namespaceSelector:
        matchLabels:
          name: auth-service
    ports:
    - protocol: TCP
      port: 443
```

## Service Mesh Integration

When using a service mesh like Istio, disable mTLS for NNG mesh ports since NNG has its own security mechanisms:

```yaml
apiVersion: networking.istio.io/v1beta1
kind: DestinationRule
metadata:
  name: sse-proxy-mesh
spec:
  host: sse-proxy
  trafficPolicy:
    portLevelSettings:
    - port:
        number: 5555
      connectionPool:
        tcp:
          maxConnections: 1000000
```

## Monitoring and Metrics

### Prometheus Integration

```yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: sse-proxy-monitor
  labels:
    app: sse-proxy
spec:
  selector:
    matchLabels:
      app: sse-proxy
  endpoints:
  - port: metrics
    interval: 30s
```

### Horizontal Pod Autoscaler

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: sse-proxy-hpa
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: sse-proxy
  minReplicas: 3
  maxReplicas: 50
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 70
  - type: Resource
    resource:
      name: memory
      target:
        type: Utilization
        averageUtilization: 80
```

## Configuration Management

Use ConfigMaps for configuration:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: sse-proxy-config
data:
  proxy.yaml: |
    log_level: "info"
    http:
      bind_address: "0.0.0.0:8080"
    # ... other configuration
```

Mount the ConfigMap in the pod:

```yaml
volumeMounts:
- name: config
  mountPath: /app/config
volumes:
- name: config
  configMap:
    name: sse-proxy-config
```

## Security Best Practices

### Pod Security Standards

```yaml
securityContext:
  runAsNonRoot: true
  runAsUser: 1001
  runAsGroup: 1001
  fsGroup: 1001
```

### Security Context for Containers

```yaml
securityContext:
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities:
    drop:
    - ALL
```

## Rolling Updates

Configure rolling updates for zero-downtime deployments:

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxUnavailable: 1
    maxSurge: 1
```

This ensures that at least (replicas - 1) pods are always available during updates.