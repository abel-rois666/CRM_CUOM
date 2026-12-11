import { useState, useEffect, useCallback } from 'react';
import { supabase } from '../lib/supabase';
import { Lead, QuickFilterType } from '../types';

export const useKanbanData = (
    filters: {
        advisorId: string;
        programId: string;
        searchTerm: string;
        quickFilter?: QuickFilterType;
        userId?: string;
        userRole?: 'admin' | 'advisor' | 'moderator';
    },
    enabled: boolean = true
) => {
    const [leads, setLeads] = useState<Lead[]>([]);
    const [loading, setLoading] = useState(false);

    const fetchLeads = useCallback(async () => {
        if (!enabled) return;

        setLoading(true);
        try {
            let query: any;

            const selectColumns = `
                id, first_name, paternal_last_name, maternal_last_name, email, phone,
                status_id, advisor_id, program_id, source_id, turno_id, registration_date,
                has_unread_messages, enrollment_status, estado_transferencia, observaciones_transferencia,
                appointments (*, created_by(full_name)),
                follow_ups (*, created_by(full_name)),
                status_history (*, created_by(full_name))
            `;

            if (filters.quickFilter && filters.userId) {
                query = supabase
                    .rpc('get_quick_filter_leads', {
                        filter_type: filters.quickFilter,
                        requesting_user_id: filters.userId
                    })
                    .select(selectColumns);
            } else {
                query = supabase
                    .from('leads')
                    .select(selectColumns);
            }

            if (filters.userRole === 'advisor' && filters.userId) {
                query = query.eq('advisor_id', filters.userId);
            }

            if (filters.advisorId !== 'all') {
                query = query.eq('advisor_id', filters.advisorId);
            }

            if (filters.programId !== 'all') {
                query = query.eq('program_id', filters.programId);
            }

            if (filters.searchTerm) {
                query = query.or(`first_name.ilike.%${filters.searchTerm}%,paternal_last_name.ilike.%${filters.searchTerm}%,email.ilike.%${filters.searchTerm}%,phone.ilike.%${filters.searchTerm}%`);
            }

            query = query.order('registration_date', { ascending: false }).limit(1000);

            const { data, error } = await query;

            if (error) throw error;

            setLeads((data as any[]) || []);
        } catch (error) {
            console.error('Error fetching kanban leads:', error);
        } finally {
            setLoading(false);
        }
    }, [filters.advisorId, filters.programId, filters.searchTerm, filters.quickFilter, filters.userId, filters.userRole, enabled]);

    useEffect(() => {
        if (enabled) {
            fetchLeads();
        }
    }, [fetchLeads, enabled]);

    const updateLocalLead = useCallback((leadId: string, updates: Partial<Lead>) => {
        setLeads(prev => prev.map(l => {
            if (l.id !== leadId) return l;
            return {
                ...l,
                ...updates,
                appointments: updates.appointments ?? l.appointments,
                follow_ups: updates.follow_ups ?? l.follow_ups,
                status_history: updates.status_history ?? l.status_history,
            };
        }));
    }, []);

    return {
        leads,
        loading,
        refreshKanban: fetchLeads,
        updateLocalLead
    };
};
