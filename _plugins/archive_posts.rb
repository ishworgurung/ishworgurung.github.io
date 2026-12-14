# Archived posts.
#
# A post whose front matter says `archive: true` is archived: it is dropped
# from the site entirely, so it gets no page and appears nowhere (blog list,
# latest posts, related posts, feed, sitemap, search index). A post with
# `archive: false`, or with no `archive` field at all, is published as usual.
#
# The file stays in _posts/, so un-archiving is just removing the field or
# setting it to false. Linking to an archived post with `post_url` fails the
# build, on purpose, so a published page never points at a page that is gone.
module Site
  module Archive
    module_function

    def archived?(doc)
      %w[true yes].include?(doc.data["archive"].to_s.strip.downcase)
    end

    # `posts` in the repo root is a symlink to `_posts`, so Jekyll also reads
    # every post there as a plain page (at /posts/<name>/). Those copies must
    # follow the same rule, or an archived post would stay reachable.
    def drop_archived_pages(site)
      site.pages.reject! { |page| archived?(page) }
    end
  end
end

Jekyll::Hooks.register :site, :post_read do |site|
  Site::Archive.drop_archived_pages(site)
  archived, kept = site.posts.docs.partition { |doc| Site::Archive.archived?(doc) }
  next if archived.empty?

  site.posts.docs.replace(kept)
  Jekyll.logger.info "Archive:", "skipping #{archived.size} archived post(s): " +
                                 archived.map { |d| File.basename(d.path) }.join(", ")
end
