# Connection Pool Implementation

## Overview

The connection pool component manages all client connections to the SSE proxy system. It tracks connection state, manages topic subscriptions, and handles connection lifecycle events.

## Key Features

- Connection tracking and management
- Topic subscription handling
- Connection lifecycle management
- Periodic cleanup of expired connections
- Metrics collection

## Architecture

The connection pool maintains an in-memory representation of all active connections and their associated data. It uses efficient data structures to track connections and subscriptions.

### Main Components

1. **ConnectionPool**: The main pool struct that manages connections
2. **Connection**: Represents an individual client connection
3. **Subscription Management**: Tracks topic subscriptions
4. **Cleanup Timer**: Periodically removes expired connections
5. **Metrics Collection**: Collects connection-related metrics

## Implementation Details

### Initialization

The connection pool is initialized with a reference to the configuration manager:

```zig
var connection_pool = ConnectionPool.init(allocator, config_manager);
```

### Connection Management

The pool manages connections through several key operations:
- **addConnection**: Adds a new connection to the pool
- **removeConnection**: Removes a connection from the pool
- **getConnection**: Retrieves a connection by ID

### Subscription Management

The pool tracks topic subscriptions:
- **subscribeToTopic**: Subscribes a connection to a topic
- **unsubscribeFromTopic**: Unsubscribes a connection from a topic
- **getSubscribersForTopic**: Retrieves all subscribers for a topic
- **getSubscriberCountForTopic**: Gets the count of subscribers for a topic

### Connection Lifecycle

The connection pool manages the complete lifecycle of connections:
1. **Creation**: When a client connects
2. **Authentication**: JWT verification
3. **Subscription**: Topic subscription
4. **Activity**: Tracking connection activity
5. **Expiration**: Automatic cleanup of inactive connections

### Periodic Cleanup

A background thread periodically cleans up expired connections based on the configured timeout.

## Data Structures

### Connection

The Connection struct contains:
- Unique connection ID
- Topic UUID
- JWT hash
- Creation and activity timestamps
- Connection state
- User agent and remote address
- Message statistics

### ConnectionState

The connection state enum includes:
- **connecting**: Connection is being established
- **authenticated**: Connection has been authenticated
- **active**: Connection is active and processing events
- **closing**: Connection is being closed
- **closed**: Connection has been closed

## Configuration

The connection pool uses the following configuration parameters:

- `http.max_connections`: Maximum number of concurrent connections
- `http.connection_timeout_sec`: Connection timeout in seconds
- `http.keepalive_interval_sec`: Keep-alive interval for connections

## Metrics

The connection pool collects several metrics:
- Active connections count
- Total connections
- Connection errors
- Messages sent
- Bytes sent
- Authentication failures
- Rate limit exceeded events

## Error Handling

The connection pool handles various error conditions:
- Connection not found
- Not running
- Already running
- Subscription errors

## Testing

The connection pool includes unit tests that verify:
- Initialization and deinitialization
- Connection management
- Subscription management
- Cleanup functionality
- Metrics collection