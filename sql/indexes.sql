CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_concept_relationship_1 ON @core.concept_relationship (concept_id_1, relationship_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_concept_relationship_2 ON @core.concept_relationship (concept_id_2, relationship_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_concept_ancestor_anc ON @core.concept_ancestor (ancestor_concept_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_concept_vocab_code ON @core.concept (vocabulary_id, concept_code)
