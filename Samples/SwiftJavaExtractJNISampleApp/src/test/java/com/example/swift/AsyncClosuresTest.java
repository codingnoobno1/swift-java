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

package com.example.swift;

import org.junit.jupiter.api.Test;
import org.swift.swiftkit.core.SwiftArena;

import java.io.IOException;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;

public class AsyncClosuresTest {

    private static final long TIMEOUT_SECONDS = 10;

    @Test
    void asyncClosure_completedLaterOnAnotherThread() throws Exception {
        ExecutorService executor = Executors.newSingleThreadExecutor();
        try {
            // snippet.asyncClosureUsageJava
            CompletableFuture<Long> sum = MySwiftLibrary.asyncClosureSum(value ->
                CompletableFuture.supplyAsync(() -> value * 10, executor));

            assertEquals(30L, sum.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
            // snippet.end
        } finally {
            executor.shutdown();
        }
    }

    @Test
    void asyncClosure_alreadyCompletedFuture() throws Exception {
        CompletableFuture<Long> sum = MySwiftLibrary.asyncClosureSum(value ->
            CompletableFuture.completedFuture(value + 100));

        assertEquals(203L, sum.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
    }

    @Test
    void asyncClosure_void() throws Exception {
        AtomicInteger calls = new AtomicInteger();
        CompletableFuture<Long> result = MySwiftLibrary.asyncClosureVoid(() ->
            CompletableFuture.runAsync(calls::incrementAndGet));

        assertEquals(2L, result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
        assertEquals(2, calls.get());
    }

    @Test
    void asyncClosure_string() throws Exception {
        CompletableFuture<String> result = MySwiftLibrary.asyncClosureThrowing(() ->
            CompletableFuture.supplyAsync(() -> "hello"));

        assertEquals("hello!", result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
    }

    @Test
    void asyncClosure_primitives() throws Exception {
        CompletableFuture<String> result = MySwiftLibrary.asyncClosurePrimitives(
            () -> CompletableFuture.completedFuture(true),
            () -> CompletableFuture.supplyAsync(() -> 42),
            () -> CompletableFuture.supplyAsync(() -> 1.5));

        assertEquals("true 42 1.5", result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
    }

    @Test
    void asyncClosure_returningSwiftClass() throws Exception {
        try (var arena = SwiftArena.ofConfined()) {
            MySwiftClass object = MySwiftClass.init(3, 4, arena);
            CompletableFuture<Long> result = MySwiftLibrary.asyncClosureReturningClass(() ->
                CompletableFuture.supplyAsync(() -> object));

            assertEquals(7L, result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
        }
    }

    @Test
    void asyncClosure_failedFuture_rethrowsOriginalException() {
        IOException original = new IOException("boom");
        CompletableFuture<String> result = MySwiftLibrary.asyncClosureThrowing(() ->
            CompletableFuture.failedFuture(original));

        ExecutionException e = assertThrows(ExecutionException.class,
            () -> result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
        assertSame(original, e.getCause());
    }

    @Test
    void asyncClosure_failedDependentStage_unwrapsCompletionException() {
        IllegalStateException original = new IllegalStateException("from a dependent stage");
        CompletableFuture<String> result = MySwiftLibrary.asyncClosureThrowing(() ->
            // `supplyAsync` wraps the exception in a CompletionException
            CompletableFuture.supplyAsync(() -> { throw original; }));

        ExecutionException e = assertThrows(ExecutionException.class,
            () -> result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
        assertSame(original, e.getCause());
    }

    @Test
    void asyncClosure_throwingSynchronously_rethrowsOriginalException() {
        IOException original = new IOException("thrown before returning a future");
        CompletableFuture<String> result = MySwiftLibrary.asyncClosureThrowing(() -> {
            throw original;
        });

        ExecutionException e = assertThrows(ExecutionException.class,
            () -> result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
        assertSame(original, e.getCause());
    }

    @Test
    void asyncClosure_errorHandledInSwift() throws Exception {
        CompletableFuture<Long> result = MySwiftLibrary.asyncClosureHandledInSwift(() ->
            CompletableFuture.failedFuture(new IOException("handled")));

        assertEquals(-1L, result.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
    }

    @Test
    void asyncClosure_pendingFuturesDoNotBlockSwiftThreads() throws Exception {
        // Far more pending futures than Swift has concurrency threads. Every future is completed
        // only once all of them have been requested, so this would deadlock if Swift blocked
        // a thread while waiting for each one.
        int count = 64;
        List<CompletableFuture<Long>> pending = new ArrayList<>();

        CompletableFuture<Long> sum = MySwiftLibrary.asyncClosureConcurrently(count, value -> {
            CompletableFuture<Long> future = new CompletableFuture<>();
            List<CompletableFuture<Long>> toComplete = null;
            synchronized (pending) {
                pending.add(future);
                if (pending.size() == count) {
                    toComplete = new ArrayList<>(pending);
                }
            }
            if (toComplete != null) {
                for (CompletableFuture<Long> f : toComplete) {
                    f.complete(1L);
                }
            }
            return future;
        });

        assertEquals((long) count, sum.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
    }

    /// The closure runs on threads of Swift's cooperative pool, which never return to Java.
    /// Local refs made there must not keep the futures alive until those threads detach.
    @Test
    void asyncClosure_futuresAreCollectable() throws Exception {
        int count = 100;
        List<WeakReference<CompletableFuture<Long>>> futures = new ArrayList<>();

        CompletableFuture<Long> sum = MySwiftLibrary.asyncClosureConcurrently(count, value -> {
            CompletableFuture<Long> future = CompletableFuture.supplyAsync(() -> 1L);
            synchronized (futures) {
                futures.add(new WeakReference<>(future));
            }
            return future;
        });
        assertEquals((long) count, sum.get(TIMEOUT_SECONDS, TimeUnit.SECONDS));

        long alive = count;
        for (int attempt = 0; attempt < 10 && alive > 0; attempt++) {
            System.gc();
            Thread.sleep(50);
            synchronized (futures) {
                alive = futures.stream().filter(ref -> ref.get() != null).count();
            }
        }

        // The last futures may still be referenced by a frame that is being popped.
        assertTrue(alive <= 5, alive + " of " + count + " futures are still reachable");
    }

    @Test
    void escapingAsyncClosure_calledLater() throws Exception {
        try (var arena = SwiftArena.ofConfined()) {
            AsyncClosureStore store = AsyncClosureStore.init(arena);
            store.setOp(value -> CompletableFuture.supplyAsync(() -> value * 2));

            assertEquals(42L, store.call(21).get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
            assertEquals(10L, store.call(5).get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
        }
    }

    @Test
    void escapingAsyncClosure_failureReachesJavaCaller() {
        try (var arena = SwiftArena.ofConfined()) {
            AsyncClosureStore store = AsyncClosureStore.init(arena);
            IllegalArgumentException original = new IllegalArgumentException("bad value");
            store.setOp(value -> CompletableFuture.failedFuture(original));

            ExecutionException e = assertThrows(ExecutionException.class,
                () -> store.call(1).get(TIMEOUT_SECONDS, TimeUnit.SECONDS));
            assertSame(original, e.getCause());
        }
    }
}
