ALTER TABLE "later_items" ADD COLUMN "labels" jsonb DEFAULT '[]'::jsonb NOT NULL;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "labels_assigned" boolean DEFAULT false NOT NULL;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "label_attempts" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "label_retry_at" timestamp with time zone;--> statement-breakpoint
ALTER TABLE "later_items" ADD COLUMN "is_favorite" boolean DEFAULT false NOT NULL;--> statement-breakpoint
CREATE INDEX "later_items_labels_pending_idx" ON "later_items" USING btree ("saved_at","id") WHERE "later_items"."deleted_at" is null and not "later_items"."labels_assigned" and "later_items"."kind" = 'article';