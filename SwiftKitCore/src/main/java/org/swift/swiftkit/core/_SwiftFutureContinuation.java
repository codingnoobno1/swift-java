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

package org.swift.swiftkit.core;

import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.function.BiConsumer;

/**
 * Resumes a suspended Swift task once a {@link CompletableFuture} completes.
 * <p>
 * Used by jextract generated code to {@code await} the future returned by a Java implementation
 * of a Swift {@code async} closure, without blocking a Swift concurrency thread while waiting.
 * </p>
 * <p>
 * This is an implementation detail of generated code and should not be used directly.
 * </p>
 */
public final class _SwiftFutureContinuation implements BiConsumer<Object, Throwable> {

    /** Pointer to the Swift continuation, which is resumed and released exactly once. */
    private final long continuationPointer;

    private _SwiftFutureContinuation(long continuationPointer) {
        this.continuationPointer = continuationPointer;
    }

    /**
     * Resume the Swift continuation at {@code continuationPointer} when {@code future} completes.
     * <p>
     * If the future has already completed, the continuation is resumed on the calling thread
     * before this method returns.
     * </p>
     */
    public static void whenComplete(CompletableFuture<?> future, long continuationPointer) {
        future.whenComplete(new _SwiftFutureContinuation(continuationPointer));
    }

    @Override
    public void accept(Object value, Throwable error) {
        // Dependent stages wrap the original exception; Swift should see the one the closure failed with.
        if (error instanceof CompletionException && error.getCause() != null) {
            error = error.getCause();
        }
        resume(continuationPointer, value, error);
    }

    private static native void resume(long continuationPointer, Object value, Throwable error);
}
