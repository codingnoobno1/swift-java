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

import JExtractSwiftLib
import SwiftJavaConfigurationShared
import Testing

@Suite
struct JNIAsyncClosureTests {

  @Test
  func asyncClosure_javaBindings() throws {
    let source =
      """
      public func asyncClosure(op: (Int64) async -> Int64) async -> Int64 {}
      """

    try assertOutput(
      input: source,
      .jni,
      .java,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        public static class asyncClosure {
          /** Corresponds to the Swift closure parameter of type {@code (Int64) async -> Int64}. */
          @FunctionalInterface
          public interface op {
            java.util.concurrent.CompletableFuture<java.lang.Long> apply(long _0);

            default java.util.concurrent.CompletableFuture<java.lang.Long> invoke(long _0) {
              return apply(_0);
            }
          }
        }
        """,
        """
        public static java.util.concurrent.CompletableFuture<java.lang.Long> asyncClosure(com.example.swift.SwiftModule.asyncClosure.op op) {
        """,
      ],
      notExpectedChunks: [
        // A synchronous `java.util.function` interface can't return a future.
        "java.util.function.LongUnaryOperator"
      ]
    )
  }

  @Test
  func asyncVoidClosure_javaBindings() throws {
    let source =
      """
      public func asyncVoidClosure(op: () async -> Void) async {}
      """

    try assertOutput(
      input: source,
      .jni,
      .java,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        public interface op {
          java.util.concurrent.CompletableFuture<java.lang.Void> apply();

          default java.util.concurrent.CompletableFuture<java.lang.Void> invoke() {
            return apply();
          }
        }
        """
      ],
      notExpectedChunks: [
        "java.lang.Runnable"
      ]
    )
  }

  @Test
  func asyncThrowingClosure_javaBindings() throws {
    let source =
      """
      public func asyncThrowingClosure(op: () async throws -> String) async throws -> String {}
      """

    try assertOutput(
      input: source,
      .jni,
      .java,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        public interface op {
          java.util.concurrent.CompletableFuture<java.lang.String> apply() throws Exception;

          default java.util.concurrent.CompletableFuture<java.lang.String> invoke() throws Exception {
            return apply();
          }
        }
        """
      ]
    )
  }

  @Test
  func asyncClosure_swiftThunks() throws {
    let source =
      """
      public func asyncClosure(op: (Int64) async -> Int64) async -> Int64 {}
      """

    try assertOutput(
      input: source,
      .jni,
      .swift,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        @JavaInterface("com.example.swift.SwiftModule$asyncClosure$op")
        public struct JavaSwiftModule_asyncClosure_op {
          @JavaMethod
          public func apply(_ _0: Int64) -> JavaCompletableFuture<JavaObject>!
        }
        """,
        // Non-escaping async closures also use the `@JavaInterface` wrapper,
        // which looks up the JNI environment of the thread the closure is called on.
        """
        let swiftResult$ = await SwiftModule.asyncClosure(op: { () -> (Int64) async -> Int64 in
          guard let op else {
            fatalError("op is null")
          }
          let javaInterface_op$ = JavaSwiftModule_asyncClosure_op(javaThis: op, environment: environment)
          return { _0 in
            let environment$ = try! JavaVirtualMachine.shared().environment()
            let future$ = try! environment$.withLocalFrame(capacity: 6) {
              javaInterface_op$.apply(_0)
            }
            let futureValue$ = await _awaitJavaFutureNonThrowing(future$, closureDescription: "op: (Int64) async -> Int64")
            return try! JavaVirtualMachine.shared().environment().withLocalFrame { () -> Int64 in
              guard let boxed$ = futureValue$?.as(JavaLong.self) else {
                fatalError("Upcall to apply did not complete with a non-null java.lang.Long")
              }
              return boxed$.longValue()
            }
          }
        }()
        )
        """,
      ],
      notExpectedChunks: [
        // Must not call into the closure with the JNI environment captured by the thunk.
        "GetMethodID(environment, class$"
      ]
    )
  }

  @Test
  func asyncVoidClosure_swiftThunks() throws {
    let source =
      """
      public func asyncVoidClosure(op: () async -> Void) async {}
      """

    try assertOutput(
      input: source,
      .jni,
      .swift,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        return {
          let environment$ = try! JavaVirtualMachine.shared().environment()
          let future$ = try! environment$.withLocalFrame(capacity: 4) {
            javaInterface_op$.apply()
          }
          _ = await _awaitJavaFutureNonThrowing(future$, closureDescription: "op: () async -> Void")
        }
        """
      ]
    )
  }

  @Test
  func asyncThrowingEscapingClosure_swiftThunks() throws {
    let source =
      """
      public func setAsyncHandler(handler: @escaping (Int64) async throws -> String) {}
      """

    try assertOutput(
      input: source,
      .jni,
      .swift,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        @JavaInterface("com.example.swift.SwiftModule$setAsyncHandler$handler")
        public struct JavaSwiftModule_setAsyncHandler_handler {
          @JavaMethod
          public func apply(_ _0: Int64) throws -> JavaCompletableFuture<JavaObject>!
        }
        """,
        """
        return { _0 in
          let environment$ = try! JavaVirtualMachine.shared().environment()
          let future$ = try environment$.withLocalFrame(capacity: 6) {
            try javaInterface_handler$.apply(_0)
          }
          let futureValue$ = try await _awaitJavaFuture(future$, closureDescription: "handler: @escaping (Int64) async throws -> String")
          return try! JavaVirtualMachine.shared().environment().withLocalFrame { () -> String in
            guard let boxed$ = futureValue$?.as(JavaString.self) else {
              fatalError("Upcall to apply did not complete with a non-null java.lang.String")
            }
            return boxed$.toString()
          }
        }
        """,
      ]
    )
  }

  @Test
  func asyncClosureReturningClass_swiftThunks() throws {
    let source =
      """
      public class MyClass {}
      public func asyncClosure(op: () async -> MyClass) async {}
      """

    try assertOutput(
      input: source,
      .jni,
      .swift,
      detectChunkByInitialLines: 1,
      expectedChunks: [
        """
        return {
          let environment$ = try! JavaVirtualMachine.shared().environment()
          let future$ = try! environment$.withLocalFrame(capacity: 4) {
            javaInterface_op$.apply()
          }
          let futureValue$ = await _awaitJavaFutureNonThrowing(future$, closureDescription: "op: () async -> MyClass")
          return try! JavaVirtualMachine.shared().environment().withLocalFrame { () -> MyClass in
            guard let unwrapped$ = futureValue$ else {
              fatalError("Upcall to apply completed with null")
            }
            let result$MemoryAddress$ = unwrapped$.as(JavaJNISwiftInstance.self)!.memoryAddress()
            let result$Pointer = UnsafeMutablePointer<MyClass>(bitPattern: Int(result$MemoryAddress$))!
            return result$Pointer.pointee
          }
        }
        """
      ]
    )
  }

  @Test
  func asyncClosure_legacyFutureMode_isNotExported() throws {
    // `SimpleCompletableFuture` has no completion callback, so the closure's future can't be awaited.
    var config = Configuration()
    config.asyncFuncMode = .legacyFuture

    try assertOutput(
      input: "public func asyncClosure(op: () async -> Void) async {}",
      config: config,
      .jni,
      .java,
      expectedChunks: [],
      notExpectedChunks: ["asyncClosure("]
    )
  }

  @Test
  func asyncClosure_unsupportedResult_isNotExported() throws {
    try assertOutput(
      input: "public func asyncClosure(op: () async -> Int64?) async {}",
      .jni,
      .java,
      expectedChunks: [],
      notExpectedChunks: ["asyncClosure("]
    )
  }
}
