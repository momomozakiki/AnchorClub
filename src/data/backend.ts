import { isDemoMode } from '../config'
import { demoBackend } from './demoBackend'
import { makeSupabaseBackend } from './supabaseBackend'
import type { Backend } from './types'

export const backend: Backend = isDemoMode ? demoBackend : makeSupabaseBackend()
