# SSE Client Protocol

## Overview

The SSE (Server-Sent Events) Client Protocol defines how clients connect to the SSE proxy and receive real-time updates. It's based on the standard HTTP/1.1 protocol with specific headers and response formats.

## Connection Establishment

### Client Request

Clients establish connections by sending an HTTP GET request to the SSE endpoint:

```
GET /events/{uuid}?jwt={token} HTTP/1.1
Host: proxy.example.com
Accept: text/event-stream
Cache-Control: no-cache
Connection: keep-alive
```

Where:
- `{uuid}` is the topic UUID the client wants to subscribe to
- `{token}` is the JWT authentication token

### Server Response

Upon successful validation, the server responds with:

```
HTTP/1.1 200 OK
Content-Type: text/event-stream
Cache-Control: no-cache
Connection: keep-alive
Access-Control-Allow-Origin: *

```

The response headers are critical:
- `Content-Type: text/event-stream` identifies this as an SSE connection
- `Cache-Control: no-cache` prevents caching of events
- `Connection: keep-alive` keeps the connection open
- `Access-Control-Allow-Origin: *` allows cross-origin requests

## Event Stream Format

Once the connection is established, the server sends events in the following format:

```
id: {event_id}
event: {event_type}
data: {json_data}

```

Where:
- `id`: A unique identifier for the event (optional)
- `event`: The event type (optional, defaults to "message")
- `data`: The event payload (required)

Multiple data lines can be sent for a single event:

```
id: 1
event: user_message
data: {"type": "user_message", "content": "Hello World", "timestamp": 1640995200}
data: {"sender": "user123", "receiver": "user456"}

```

## Connection Keep-Alive

To maintain the connection, the server periodically sends heartbeat events:

```
id: 2  
event: heartbeat
data: {"timestamp": 1640995230}

```

## Client-Side Implementation

### JavaScript Example

```javascript
const uuid = '550e8400-e29b-41d4-a716-446655440000';
const jwt = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...';
const eventSource = new EventSource(`https://proxy.example.com/events/${uuid}?jwt=${jwt}`);

eventSource.onmessage = function(event) {
    const data = JSON.parse(event.data);
    console.log('Received message:', data);
};

eventSource.onerror = function(err) {
    console.error('EventSource failed:', err);
};
```

## Error Handling

### HTTP Error Responses

The server may return various HTTP error codes during connection establishment:

- `400 Bad Request`: Malformed request or missing parameters
- `401 Unauthorized`: Invalid or missing JWT token
- `403 Forbidden`: Valid token but insufficient permissions
- `404 Not Found`: Invalid topic UUID
- `500 Internal Server Error`: Server-side processing error
- `503 Service Unavailable`: Server overloaded or maintenance

### Client Reconnection

Clients should implement automatic reconnection with exponential backoff:

```javascript
let retryCount = 0;
const maxRetryDelay = 30000; // 30 seconds

eventSource.onerror = function(err) {
    // Calculate delay with exponential backoff
    const delay = Math.min(1000 * Math.pow(2, retryCount), maxRetryDelay);
    retryCount++;
    
    // Reconnect after delay
    setTimeout(() => {
        eventSource.close();
        eventSource = new EventSource(url);
    }, delay);
};
```

## Performance Considerations

### Connection Limits

- Each proxy instance supports up to 1,000,000 concurrent connections
- Clients should implement connection pooling for multiple topics
- Long-lived connections reduce connection establishment overhead

### Message Size

- Keep individual messages small for optimal performance
- Large messages should be chunked or sent as references to external storage
- Typical message size should be under 1KB

### Bandwidth Usage

- SSE is unidirectional (server to client only)
- Clients should use separate HTTP requests for client-to-server communication
- Heartbeat frequency balances connection health with bandwidth usage

## Security Considerations

### Authentication

- All connections must include a valid JWT token
- Tokens should have a short expiration time
- Tokens should be scoped to specific topics/permissions

### Transport Security

- Always use HTTPS in production environments
- Implement proper CORS policies
- Validate all input parameters