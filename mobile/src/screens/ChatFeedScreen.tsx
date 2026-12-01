import React, { useMemo, useState } from 'react';
import {
  FlatList,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import type { ControlAction, TaskSnapshot } from '../protocol/types';
import type { TransportMode } from '../protocol/PhoneSession';
import { PixelCoreView } from '../render/PixelCoreView';

interface Props {
  mode: TransportMode;
  tasks: TaskSnapshot[];
  lastError: string | null;
  soundEnabled: boolean;
  onToggleSound: () => void;
  onUnpair: () => void;
  onControl: (
    taskID: string,
    action: ControlAction,
    opts?: { value?: string; cwd?: string; model?: string },
  ) => void;
}

export const ChatFeedScreen: React.FC<Props> = ({
  mode,
  tasks,
  lastError,
  soundEnabled,
  onToggleSound,
  onUnpair,
  onControl,
}) => {
  const [prompt, setPrompt] = useState('');
  const [targetTaskID, setTargetTaskID] = useState<string>('new');
  const [model, setModel] = useState<'flash' | 'pro'>('flash');

  const orderedTasks = useMemo(() => {
    return [...tasks].sort((a, b) => {
      const aUrgent = a.lifecycle === 'waitingApproval' ? 1 : 0;
      const bUrgent = b.lifecycle === 'waitingApproval' ? 1 : 0;
      if (aUrgent !== bUrgent) return bUrgent - aUrgent;
      return b.updatedAt - a.updatedAt;
    });
  }, [tasks]);

  const handleSend = () => {
    const trimmed = prompt.trim();
    if (!trimmed) return;
    onControl(targetTaskID, 'prompt', { value: trimmed, model });
    setPrompt('');
  };

  const modeBadgeColor =
    mode === 'lan' ? '#4ADE80' : mode === 'relay' ? '#60A5FA' : '#F87171';

  return (
    <KeyboardAvoidingView
      style={styles.container}
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
      <View style={styles.header}>
        <View style={styles.headerLeft}>
          <View style={[styles.dot, { backgroundColor: modeBadgeColor }]} />
          <Text style={styles.headerTitle}>AGYPAGER · {mode.toUpperCase()}</Text>
        </View>
        <View style={styles.headerActions}>
          <Pressable onPress={onToggleSound} style={styles.headerBtn}>
            <Text style={styles.headerBtnText}>{soundEnabled ? 'SFX ON' : 'SFX OFF'}</Text>
          </Pressable>
          <Pressable onPress={onUnpair} style={styles.headerBtn}>
            <Text style={styles.headerBtnText}>Unpair</Text>
          </Pressable>
        </View>
      </View>

      {lastError ? <Text style={styles.errorBanner}>{lastError}</Text> : null}

      <FlatList
        data={orderedTasks}
        keyExtractor={(item) => item.id}
        contentContainerStyle={styles.list}
        ListEmptyComponent={
          <Text style={styles.emptyText}>
            No active Antigravity sessions yet. Send a prompt below or start `agy` on your computer.
          </Text>
        }
        renderItem={({ item }) => {
          const isApproval = item.lifecycle === 'waitingApproval';
          const isSelected = targetTaskID === item.id;
          return (
            <Pressable
              onPress={() => {
                setTargetTaskID(isSelected ? 'new' : item.id);
                if (item.isUnread) onControl(item.id, 'markRead');
              }}
              style={[
                styles.card,
                isApproval && styles.cardUrgent,
                isSelected && styles.cardSelected,
              ]}>
              <View style={styles.cardHeader}>
                <PixelCoreView lifecycle={item.lifecycle} activity={item.activity} size={28} />
                <View style={styles.cardTitleWrap}>
                  <Text style={styles.cardProject} numberOfLines={1}>
                    {item.projectName} · {item.source === 'antigravityIDE' ? 'IDE' : 'CLI'}
                  </Text>
                  <Text style={styles.cardTitle} numberOfLines={1}>
                    {item.title}
                  </Text>
                </View>
                <Text style={styles.lifecycleTag}>{item.lifecycle}</Text>
              </View>

              {item.latestStep ? (
                <Text style={styles.stepText} numberOfLines={2}>
                  ▸ {item.latestStep}
                </Text>
              ) : null}

              {item.lastAssistantMessage ? (
                <Text style={styles.replyText} numberOfLines={4}>
                  {item.lastAssistantMessage}
                </Text>
              ) : null}

              {isApproval ? (
                <View style={styles.approvalRow}>
                  <Pressable
                    style={[styles.actionBtn, styles.approveBtn]}
                    onPress={() => onControl(item.id, 'approve')}>
                    <Text style={styles.actionText}>Approve</Text>
                  </Pressable>
                  <Pressable
                    style={[styles.actionBtn, styles.denyBtn]}
                    onPress={() => onControl(item.id, 'deny')}>
                    <Text style={styles.actionText}>Deny</Text>
                  </Pressable>
                </View>
              ) : null}
            </Pressable>
          );
        }}
      />

      <View style={styles.composer}>
        <View style={styles.composerMeta}>
          <Text style={styles.targetText}>
            Target: {targetTaskID === 'new' ? 'New Conversation' : targetTaskID.slice(0, 12)}
          </Text>
          <Pressable onPress={() => setModel(model === 'flash' ? 'pro' : 'flash')}>
            <Text style={styles.modelPill}>Model: {model}</Text>
          </Pressable>
        </View>
        <View style={styles.composerRow}>
          <TextInput
            style={styles.promptInput}
            value={prompt}
            onChangeText={setPrompt}
            placeholder="Prompt Antigravity CLI / IDE..."
            placeholderTextColor="#64748B"
            multiline
          />
          <Pressable style={styles.sendBtn} onPress={handleSend}>
            <Text style={styles.sendBtnText}>Send</Text>
          </Pressable>
        </View>
      </View>
    </KeyboardAvoidingView>
  );
};

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#0A0D12' },
  header: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: 16,
    paddingTop: 52,
    paddingBottom: 12,
    borderBottomWidth: 1,
    borderBottomColor: '#1E293B',
  },
  headerLeft: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  dot: { width: 8, height: 8, borderRadius: 4 },
  headerTitle: { color: '#F8FAFC', fontSize: 13, fontWeight: '700', letterSpacing: 1 },
  headerActions: { flexDirection: 'row', gap: 10 },
  headerBtn: { paddingHorizontal: 10, paddingVertical: 5, backgroundColor: '#1E293B', borderRadius: 6 },
  headerBtnText: { color: '#CBD5E1', fontSize: 11, fontWeight: '600' },
  errorBanner: { backgroundColor: '#7F1D1D', color: '#FECACA', padding: 8, fontSize: 12, textAlign: 'center' },
  list: { padding: 14, gap: 10 },
  emptyText: { color: '#64748B', textAlign: 'center', marginTop: 48, fontSize: 14, lineHeight: 20 },
  card: {
    backgroundColor: '#11161F',
    borderRadius: 12,
    padding: 12,
    borderWidth: 1,
    borderColor: '#1E293B',
  },
  cardUrgent: { borderColor: '#FDBA4A', backgroundColor: '#1A150E' },
  cardSelected: { borderColor: '#6366F1' },
  cardHeader: { flexDirection: 'row', alignItems: 'center', gap: 10 },
  cardTitleWrap: { flex: 1 },
  cardProject: { color: '#94A3B8', fontSize: 11, fontWeight: '600' },
  cardTitle: { color: '#F1F5F9', fontSize: 14, fontWeight: '600' },
  lifecycleTag: { color: '#94A3B8', fontSize: 10, textTransform: 'uppercase' },
  stepText: { color: '#CBD5E1', fontSize: 12, marginTop: 8, fontFamily: 'Courier' },
  replyText: { color: '#E2E8F0', fontSize: 13, marginTop: 8, lineHeight: 18 },
  approvalRow: { flexDirection: 'row', gap: 10, marginTop: 12 },
  actionBtn: { flex: 1, paddingVertical: 10, borderRadius: 8, alignItems: 'center' },
  approveBtn: { backgroundColor: '#16A34A' },
  denyBtn: { backgroundColor: '#DC2626' },
  actionText: { color: '#FFFFFF', fontWeight: '700', fontSize: 13 },
  composer: {
    borderTopWidth: 1,
    borderTopColor: '#1E293B',
    backgroundColor: '#0E131B',
    padding: 12,
    paddingBottom: 24,
  },
  composerMeta: { flexDirection: 'row', justifyContent: 'space-between', marginBottom: 8 },
  targetText: { color: '#94A3B8', fontSize: 11 },
  modelPill: { color: '#818CF8', fontSize: 11, fontWeight: '600' },
  composerRow: { flexDirection: 'row', gap: 8, alignItems: 'flex-end' },
  promptInput: {
    flex: 1,
    backgroundColor: '#161E2B',
    borderRadius: 10,
    color: '#F8FAFC',
    paddingHorizontal: 12,
    paddingVertical: 10,
    maxHeight: 100,
    fontSize: 14,
  },
  sendBtn: { backgroundColor: '#6366F1', borderRadius: 10, paddingHorizontal: 16, paddingVertical: 12 },
  sendBtnText: { color: '#FFFFFF', fontWeight: '700', fontSize: 14 },
});
