//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift.org project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of Swift.org project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

// snippet.asyncClosureDefinition
public func asyncClosureSum(_ op: (Int64) async -> Int64) async -> Int64 {
  let first = await op(1)
  let second = await op(2)
  return first + second
}

public func asyncClosureThrowing(_ op: () async throws -> String) async throws -> String {
  try await op() + "!"
}
// snippet.end

public func asyncClosureVoid(_ op: () async -> Void) async -> Int64 {
  await op()
  await op()
  return 2
}

public func asyncClosurePrimitives(
  bool: () async -> Bool,
  int32: () async -> Int32,
  double: () async -> Double
) async -> String {
  let b = await bool()
  let i = await int32()
  let d = await double()
  return "\(b) \(i) \(d)"
}

public func asyncClosureReturningClass(_ op: () async -> MySwiftClass) async -> Int64 {
  let object = await op()
  return object.x + object.y
}

/// Returns -1 when the closure fails, so the error never reaches Java.
public func asyncClosureHandledInSwift(_ op: () async throws -> Int64) async -> Int64 {
  do {
    return try await op()
  } catch {
    return -1
  }
}

/// Runs `count` invocations of `op` at the same time and sums the results.
///
/// The Java side can keep all of the futures pending until every invocation has been made,
/// which only completes if awaiting a future does not block a Swift concurrency thread.
public func asyncClosureConcurrently(count: Int64, _ op: @escaping (Int64) async -> Int64) async -> Int64 {
  nonisolated(unsafe) let op = op
  return await withTaskGroup(of: Int64.self) { group in
    for i in 0..<count {
      group.addTask {
        await op(i)
      }
    }
    var sum: Int64 = 0
    for await value in group {
      sum += value
    }
    return sum
  }
}

/// Keeps an escaping async closure and calls it later.
public class AsyncClosureStore {
  private var op: ((Int64) async throws -> Int64)?

  public init() {}

  public func setOp(_ op: @escaping (Int64) async throws -> Int64) {
    self.op = op
  }

  public func call(_ value: Int64) async throws -> Int64 {
    guard let op else {
      return -1
    }
    return try await op(value)
  }
}
