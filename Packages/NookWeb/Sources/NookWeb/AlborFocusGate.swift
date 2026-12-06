// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFocusGate.swift
//  NookWeb
//
//  Albor: the focus timer's quiet sites. While a focus session runs the app sets `handle`; a page's
//  main-frame load asks it first, and it returns true when it took the load (it shows its own calm
//  page instead, or lets a page through once after "Open anyway").
//

import Foundation

@MainActor
public enum AlborFocusGate {
    public static var handle: ((URL, PageSession) -> Bool)?
}
