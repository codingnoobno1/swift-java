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

import SwiftJava
import SwiftJavaJNICore

/// What a completed Java future hands back to the suspended Swift task.
///
/// Both references are global references owned by the receiver.
struct _JavaFutureOutcome: @unchecked Sendable {
  let value: jobject?
  let error: jobject?
}

typealias _JavaFutureContinuation = UnsafeContinuation<_JavaFutureOutcome, Never>

extension _JNIMethodIDCache {
  /// `org.swift.swiftkit.core._SwiftFutureContinuation`
  enum SwiftFutureContinuation {
    static let whenCompleteMethod = Method(
      name: "whenComplete",
      signature: "(Ljava/util/concurrent/CompletableFuture;J)V",
      isStatic: true
    )

    static let cache = _JNIMethodIDCache(
      className: "org/swift/swiftkit/core/_SwiftFutureContinuation",
      methods: [whenCompleteMethod]
    )
  }
}

/// Suspend until a Java `CompletableFuture` completes, without blocking the current thread.
///
/// Used by jextract generated code to await the future returned by a Java implementation
/// of a Swift `async` closure.
///
/// - Returns: The value the future completed with, or `nil` if it completed with `null`.
/// - Throws: The `Throwable` the future completed exceptionally with.
///   A `CompletionException` is unwrapped to its cause.
public func _awaitJavaFuture<T: AnyJavaObject>(
  _ future: JavaCompletableFuture<T>?,
  closureDescription: String
) async throws -> JavaObject? {
  guard let future else {
    fatalError("Java implementation of async closure '\(closureDescription)' returned a null CompletableFuture")
  }

  let outcome = await withUnsafeContinuation { (continuation: _JavaFutureContinuation) in
    let environment = try! JavaVirtualMachine.shared().environment()
    let continuationPointer = UnsafeMutablePointer<_JavaFutureContinuation>.allocate(capacity: 1)
    continuationPointer.initialize(to: continuation)

    let cache = _JNIMethodIDCache.SwiftFutureContinuation.cache
    let arguments: [jvalue] = [
      jvalue(l: future.javaThis),
      jvalue(j: Int64(Int(bitPattern: continuationPointer))),
    ]
    environment.interface.CallStaticVoidMethodA(
      environment,
      cache.javaClass,
      cache.methods[_JNIMethodIDCache.SwiftFutureContinuation.whenCompleteMethod]!,
      arguments
    )

    // Registering the callback should not fail, but if it does the callback will never run.
    // Resume with the pending exception instead of suspending forever.
    if let exception = environment.interface.ExceptionOccurred(environment) {
      environment.interface.ExceptionClear(environment)
      let continuation = continuationPointer.move()
      continuationPointer.deallocate()
      let error = environment.interface.NewGlobalRef(environment, exception)
      environment.interface.DeleteLocalRef(environment, exception)
      continuation.resume(returning: _JavaFutureOutcome(value: nil, error: error))
    }
  }

  // The task may have resumed on a different thread.
  let environment = try JavaVirtualMachine.shared().environment()
  defer {
    if let value = outcome.value {
      environment.interface.DeleteGlobalRef(environment, value)
    }
    if let error = outcome.error {
      environment.interface.DeleteGlobalRef(environment, error)
    }
  }

  if let error = outcome.error {
    throw Throwable(javaThis: error, environment: environment)
  }
  guard let value = outcome.value else {
    return nil
  }
  return JavaObject(javaThis: value, environment: environment)
}

/// Like `_awaitJavaFuture`, for `async` closures that are not `throws`.
///
/// A non-throwing Swift closure cannot report the failure, so a future that
/// completes exceptionally is a fatal error.
public func _awaitJavaFutureNonThrowing<T: AnyJavaObject>(
  _ future: JavaCompletableFuture<T>?,
  closureDescription: String
) async -> JavaObject? {
  do {
    return try await _awaitJavaFuture(future, closureDescription: closureDescription)
  } catch {
    fatalError(
      "Java implementation of non-throwing async closure '\(closureDescription)' completed exceptionally: \(error)"
    )
  }
}

/// Native implementation of `_SwiftFutureContinuation.resume`, called once when the future completes.
#if compiler(>=6.3)
@used
#endif
@_cdecl("Java_org_swift_swiftkit_core__1SwiftFutureContinuation_resume")
public func _swiftjava_SwiftFutureContinuation_resume(
  environment: UnsafeMutablePointer<JNIEnv?>!,
  thisClass: jclass,
  continuationPointer: jlong,
  value: jobject?,
  error: jobject?
) {
  guard let pointer = UnsafeMutablePointer<_JavaFutureContinuation>(bitPattern: Int(continuationPointer)) else {
    fatalError("_SwiftFutureContinuation resumed with a null continuation pointer")
  }
  let continuation = pointer.move()
  pointer.deallocate()

  // The arguments are local references, only valid until this native call returns.
  let outcome = _JavaFutureOutcome(
    value: value.flatMap { environment.interface.NewGlobalRef(environment, $0) },
    error: error.flatMap { environment.interface.NewGlobalRef(environment, $0) }
  )
  continuation.resume(returning: outcome)
}
