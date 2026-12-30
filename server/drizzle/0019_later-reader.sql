ALTER TABLE "later_items" ADD COLUMN "est_minutes_explicit" boolean DEFAULT false NOT NULL;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "content_version" text;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "reader_content" jsonb;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "reader_attempts" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
CREATE INDEX "later_items_reader_pending_idx" ON "later_items" USING btree ("saved_at","id") WHERE "later_items"."deleted_at" is null and "later_items"."reader_content" is null;--> statement-breakpoint
UPDATE "later_items"
SET "est_minutes_explicit" = true
WHERE "est_minutes" IS NOT NULL AND "deleted_at" IS NULL
  AND ("enriched_at" IS NULL OR ("source" <> 'share' AND "id" NOT LIKE 'later:task:%'));
